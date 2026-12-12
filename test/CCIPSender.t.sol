// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {CCIPSender} from "../src/CCIPSender.sol";
import {MockRouter} from "./mocks/MockRouter.sol";
import {MockLINK} from "./mocks/MockLINK.sol";
import {Client} from "../src/interfaces/Client.sol";

contract CCIPSenderTest is Test {
    CCIPSender public sender;
    MockRouter public router;
    MockLINK public link;

    address public owner = makeAddr("owner");
    address public receiver = makeAddr("receiver");

    uint64 public constant DEST_CHAIN_SELECTOR = 16015286601757825753; // example Sepolia selector style
    string public constant MESSAGE_TEXT = "Hello Cross-Chain";

    function setUp() public {
        vm.startPrank(owner);
        router = new MockRouter();
        link = new MockLINK();
        sender = new CCIPSender(address(router), address(link));
        sender.allowlistDestinationChain(DEST_CHAIN_SELECTOR, true);
        vm.stopPrank();

        // Fund owner
        vm.deal(owner, 100 ether);
        link.mint(owner, 1000 ether);
    }

    function test_Deployment() public view {
        assertEq(sender.getRouter(), address(router));
        assertEq(sender.getLinkToken(), address(link));
        assertEq(sender.owner(), owner);
    }

    function test_GetFee() public view {
        uint256 fee = sender.getFee(DEST_CHAIN_SELECTOR, receiver, MESSAGE_TEXT, address(0));
        assertEq(fee, router.baseFee());
    }

    function test_SendMessagePayNative() public {
        uint256 fee = sender.getFee(DEST_CHAIN_SELECTOR, receiver, MESSAGE_TEXT, address(0));

        vm.prank(owner);
        bytes32 messageId = sender.sendMessagePayNative{value: fee}(
            DEST_CHAIN_SELECTOR,
            receiver,
            MESSAGE_TEXT
        );

        assertTrue(messageId != bytes32(0));
        assertEq(router.lastDestChainSelector(), DEST_CHAIN_SELECTOR);
    }

    function test_SendMessagePayNativeRefundsExcess() public {
        uint256 fee = router.baseFee();
        uint256 sendValue = fee + 1 ether;

        uint256 balBefore = owner.balance;
        vm.prank(owner);
        sender.sendMessagePayNative{value: sendValue}(DEST_CHAIN_SELECTOR, receiver, MESSAGE_TEXT);

        // Excess should be refunded
        assertEq(owner.balance, balBefore - fee);
    }

    function test_SendMessageInsufficientFeeReverts() public {
        uint256 fee = router.baseFee();
        vm.prank(owner);
        vm.expectRevert();
        sender.sendMessagePayNative{value: fee - 1}(DEST_CHAIN_SELECTOR, receiver, MESSAGE_TEXT);
    }

    function test_SendMessagePayLINK() public {
        uint256 fee = sender.getFee(DEST_CHAIN_SELECTOR, receiver, MESSAGE_TEXT, address(link));

        vm.startPrank(owner);
        link.approve(address(sender), fee);
        bytes32 messageId = sender.sendMessagePayLINK(DEST_CHAIN_SELECTOR, receiver, MESSAGE_TEXT);
        vm.stopPrank();

        assertTrue(messageId != bytes32(0));
    }

    function test_UnauthorizedSenderReverts() public {
        address attacker = makeAddr("attacker");
        vm.deal(attacker, 1 ether);
        vm.prank(attacker);
        vm.expectRevert();
        sender.sendMessagePayNative{value: 1 ether}(DEST_CHAIN_SELECTOR, receiver, MESSAGE_TEXT);
    }

    function test_InvalidReceiverReverts() public {
        vm.prank(owner);
        vm.expectRevert(CCIPSender.CCIPSender__InvalidReceiver.selector);
        sender.sendMessagePayNative{value: 1 ether}(DEST_CHAIN_SELECTOR, address(0), MESSAGE_TEXT);
    }

    function test_UnsupportedChainReverts() public {
        router.setChainSupported(false);
        vm.prank(owner);
        // allowlist is true but router says unsupported
        vm.expectRevert();
        sender.sendMessagePayNative{value: 1 ether}(999999, receiver, MESSAGE_TEXT);
    }

    function testFuzz_MessageText(string calldata text) public {
        vm.assume(bytes(text).length < 500);
        uint256 fee = router.baseFee();

        vm.prank(owner);
        bytes32 id = sender.sendMessagePayNative{value: fee}(DEST_CHAIN_SELECTOR, receiver, text);
        assertTrue(id != bytes32(0));
    }
}
