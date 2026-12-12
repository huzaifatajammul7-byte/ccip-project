// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CCIPReceiver} from "./interfaces/CCIPReceiver.sol";
import {Client} from "./interfaces/Client.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title CCIPReceiverContract
 * @notice Educational Chainlink CCIP receiver.
 * @dev Inherits the official-style CCIPReceiver base. Only the CCIP Router can call
 *      `ccipReceive`. Optionally restricts which source chains and senders are accepted.
 *
 * Received payload is expected to be `abi.encode(string)`.
 * Token transfers that arrive with the message are surfaced via events (tokens are
 * delivered by the CCIP infrastructure to this contract).
 */
contract CCIPReceiverContract is CCIPReceiver, Ownable, ReentrancyGuard {
    error CCIPReceiver__SourceChainNotAllowed(uint64 sourceChainSelector);
    error CCIPReceiver__SenderNotAllowed(address sender);
    error CCIPReceiver__MessageAlreadyProcessed(bytes32 messageId);

    event MessageReceived(
        bytes32 indexed messageId,
        uint64 indexed sourceChainSelector,
        address sender,
        string text,
        uint256 tokenAmount
    );

    event SourceChainAllowlistUpdated(uint64 chainSelector, bool allowed);
    event SenderAllowlistUpdated(address sender, bool allowed);

    // Simple replay protection
    mapping(bytes32 => bool) public processedMessages;

    // Optional allowlists (if empty / false → reject)
    mapping(uint64 => bool) public allowedSourceChains;
    mapping(address => bool) public allowedSenders;

    // Last received data for easy inspection in tests / demos
    string public lastReceivedText;
    bytes32 public lastMessageId;
    uint64 public lastSourceChainSelector;
    address public lastSender;

    constructor(address router) CCIPReceiver(router) Ownable(msg.sender) {}

    // =============================================================
    //                      ADMIN
    // =============================================================

    function allowlistSourceChain(uint64 sourceChainSelector, bool allowed) external onlyOwner {
        allowedSourceChains[sourceChainSelector] = allowed;
        emit SourceChainAllowlistUpdated(sourceChainSelector, allowed);
    }

    function allowlistSender(address sender, bool allowed) external onlyOwner {
        allowedSenders[sender] = allowed;
        emit SenderAllowlistUpdated(sender, allowed);
    }

    // =============================================================
    //                   MESSAGE HANDLING
    // =============================================================

    /**
     * @notice Called by the CCIP Router. Validates source + sender, then processes payload.
     */
    function _ccipReceive(Client.Any2EVMMessage memory message) internal override nonReentrant {
        // Replay protection
        if (processedMessages[message.messageId]) {
            revert CCIPReceiver__MessageAlreadyProcessed(message.messageId);
        }

        uint64 sourceChain = message.sourceChainSelector;
        if (!allowedSourceChains[sourceChain]) {
            revert CCIPReceiver__SourceChainNotAllowed(sourceChain);
        }

        // Sender is abi-encoded address for EVM sources
        address sender = abi.decode(message.sender, (address));
        if (!allowedSenders[sender]) {
            revert CCIPReceiver__SenderNotAllowed(sender);
        }

        // Decode payload
        string memory text = abi.decode(message.data, (string));

        // Token amounts (if any) – tokens themselves are already transferred by CCIP
        uint256 totalTokens;
        for (uint256 i = 0; i < message.destTokenAmounts.length; i++) {
            totalTokens += message.destTokenAmounts[i].amount;
        }

        // Effects
        processedMessages[message.messageId] = true;
        lastReceivedText = text;
        lastMessageId = message.messageId;
        lastSourceChainSelector = sourceChain;
        lastSender = sender;

        emit MessageReceived(message.messageId, sourceChain, sender, text, totalTokens);
    }

    // =============================================================
    //                      VIEWS
    // =============================================================

    function isMessageProcessed(bytes32 messageId) external view returns (bool) {
        return processedMessages[messageId];
    }
}
