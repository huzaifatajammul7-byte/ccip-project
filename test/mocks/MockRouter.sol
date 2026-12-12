// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IRouterClient} from "../../src/interfaces/IRouterClient.sol";
import {Client} from "../../src/interfaces/Client.sol";
import {IAny2EVMMessageReceiver} from "../../src/interfaces/IAny2EVMMessageReceiver.sol";

/**
 * @title MockRouter
 * @notice Simplified mock of the CCIP Router for local Foundry tests.
 * @dev This does NOT prove real cross-chain delivery. It only allows unit-testing
 *      of sender fee logic and receiver message handling in a single EVM.
 */
contract MockRouter is IRouterClient {
    uint256 public baseFee = 0.01 ether;
    bool public chainSupported = true;

    bytes32 public lastMessageId;
    uint64 public lastDestChainSelector;
    Client.EVM2AnyMessage public lastMessage;

    event MessageSimulated(bytes32 messageId, address receiver, bytes data);

    function setBaseFee(uint256 fee) external {
        baseFee = fee;
    }

    function setChainSupported(bool supported) external {
        chainSupported = supported;
    }

    function isChainSupported(uint64) external view returns (bool) {
        return chainSupported;
    }

    function getSupportedTokens(uint64) external pure returns (address[] memory) {
        return new address[](0);
    }

    function getFee(uint64, Client.EVM2AnyMessage memory) external view returns (uint256) {
        return baseFee;
    }

    function ccipSend(uint64 destinationChainSelector, Client.EVM2AnyMessage calldata message)
        external
        payable
        returns (bytes32)
    {
        if (!chainSupported) revert UnsupportedDestinationChain(destinationChainSelector);
        if (message.feeToken == address(0) && msg.value < baseFee) {
            revert InsufficientFeeTokenAmount();
        }

        bytes32 messageId = keccak256(abi.encode(block.timestamp, msg.sender, message.data, destinationChainSelector));
        lastMessageId = messageId;
        lastDestChainSelector = destinationChainSelector;
        lastMessage = message;

        return messageId;
    }

    /**
     * @notice Simulate delivery of a message to a receiver (local testing only).
     */
    function simulateDelivery(
        address receiver,
        bytes32 messageId,
        uint64 sourceChainSelector,
        address sender,
        bytes calldata data,
        Client.EVMTokenAmount[] calldata tokenAmounts
    ) external {
        Client.Any2EVMMessage memory message = Client.Any2EVMMessage({
            messageId: messageId,
            sourceChainSelector: sourceChainSelector,
            sender: abi.encode(sender),
            data: data,
            destTokenAmounts: tokenAmounts
        });

        IAny2EVMMessageReceiver(receiver).ccipReceive(message);
        emit MessageSimulated(messageId, receiver, data);
    }
}
