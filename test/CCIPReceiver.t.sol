// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {CCIPReceiverContract} from "../src/CCIPReceiverContract.sol";
import {MockRouter} from "./mocks/MockRouter.sol";
import {Client} from "../src/interfaces/Client.sol";

contract CCIPReceiverTest is Test {
    CCIPReceiverContract public receiver;
    MockRouter public router;

    address public owner = makeAddr("owner");
    address public allowedSender = makeAddr("allowedSender");
    address public randomSender = makeAddr("randomSender");

    uint64 public constant SOURCE_CHAIN_SELECTOR = 16015286601757825753;
    bytes32 public constant MESSAGE_ID = keccak256("test-message-id");

    function setUp() public {
        vm.startPrank(owner);
        router = new MockRouter();
        receiver = new CCIPReceiverContract(address(router));
        receiver.allowlistSourceChain(SOURCE_CHAIN_SELECTOR, true);
        receiver.allowlistSender(allowedSender, true);
        vm.stopPrank();
    }

    function test_Deployment() public view {
        assertEq(receiver.getRouter(), address(router));
        assertEq(receiver.owner(), owner);
    }

    function test_SuccessfulReceive() public {
        string memory text = "Cross-chain hello";
        bytes memory data = abi.encode(text);
        Client.EVMTokenAmount[] memory tokens = new Client.EVMTokenAmount[](0);

        // Only router can deliver
        vm.prank(address(router));
        router.simulateDelivery(
            address(receiver),
            MESSAGE_ID,
            SOURCE_CHAIN_SELECTOR,
            allowedSender,
            data,
            tokens
        );

        assertEq(receiver.lastReceivedText(), text);
        assertEq(receiver.lastMessageId(), MESSAGE_ID);
        assertEq(receiver.lastSourceChainSelector(), SOURCE_CHAIN_SELECTOR);
        assertEq(receiver.lastSender(), allowedSender);
        assertTrue(receiver.isMessageProcessed(MESSAGE_ID));
    }

    function test_UnauthorizedRouterReverts() public {
        Client.Any2EVMMessage memory message = Client.Any2EVMMessage({
            messageId: MESSAGE_ID,
            sourceChainSelector: SOURCE_CHAIN_SELECTOR,
            sender: abi.encode(allowedSender),
            data: abi.encode("hi"),
            destTokenAmounts: new Client.EVMTokenAmount[](0)
        });

        // Direct call from non-router must fail
        vm.prank(makeAddr("attacker"));
        vm.expectRevert();
        receiver.ccipReceive(message);
    }

    function test_SourceChainNotAllowedReverts() public {
        Client.EVMTokenAmount[] memory tokens = new Client.EVMTokenAmount[](0);
        bytes memory data = abi.encode("hi");

        vm.prank(address(router));
        vm.expectRevert(
            abi.encodeWithSelector(
                CCIPReceiverContract.CCIPReceiver__SourceChainNotAllowed.selector,
                uint64(999)
            )
        );
        router.simulateDelivery(address(receiver), MESSAGE_ID, 999, allowedSender, data, tokens);
    }

    function test_SenderNotAllowedReverts() public {
        Client.EVMTokenAmount[] memory tokens = new Client.EVMTokenAmount[](0);
        bytes memory data = abi.encode("hi");

        vm.prank(address(router));
        vm.expectRevert(
            abi.encodeWithSelector(
                CCIPReceiverContract.CCIPReceiver__SenderNotAllowed.selector,
                randomSender
            )
        );
        router.simulateDelivery(
            address(receiver), MESSAGE_ID, SOURCE_CHAIN_SELECTOR, randomSender, data, tokens
        );
    }

    function test_ReplayProtection() public {
        Client.EVMTokenAmount[] memory tokens = new Client.EVMTokenAmount[](0);
        bytes memory data = abi.encode("once only");

        vm.startPrank(address(router));
        router.simulateDelivery(
            address(receiver), MESSAGE_ID, SOURCE_CHAIN_SELECTOR, allowedSender, data, tokens
        );

        // Second delivery of same messageId must revert
        vm.expectRevert(
            abi.encodeWithSelector(
                CCIPReceiverContract.CCIPReceiver__MessageAlreadyProcessed.selector,
                MESSAGE_ID
            )
        );
        router.simulateDelivery(
            address(receiver), MESSAGE_ID, SOURCE_CHAIN_SELECTOR, allowedSender, data, tokens
        );
        vm.stopPrank();
    }

    function test_ReceiveWithTokens() public {
        Client.EVMTokenAmount[] memory tokens = new Client.EVMTokenAmount[](1);
        tokens[0] = Client.EVMTokenAmount({token: makeAddr("token"), amount: 100 ether});

        bytes memory data = abi.encode("tokens included");

        vm.prank(address(router));
        router.simulateDelivery(
            address(receiver), MESSAGE_ID, SOURCE_CHAIN_SELECTOR, allowedSender, data, tokens
        );

        assertEq(receiver.lastReceivedText(), "tokens included");
    }

    function testFuzz_Payload(string calldata text) public {
        vm.assume(bytes(text).length < 300);
        bytes memory data = abi.encode(text);
        Client.EVMTokenAmount[] memory tokens = new Client.EVMTokenAmount[](0);
        bytes32 id = keccak256(abi.encode(text, block.timestamp));

        vm.prank(address(router));
        router.simulateDelivery(
            address(receiver), id, SOURCE_CHAIN_SELECTOR, allowedSender, data, tokens
        );

        assertEq(receiver.lastReceivedText(), text);
        assertTrue(receiver.isMessageProcessed(id));
    }
}
