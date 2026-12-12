// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IRouterClient} from "./interfaces/IRouterClient.sol";
import {Client} from "./interfaces/Client.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title CCIPSender
 * @notice Educational Chainlink CCIP sender contract.
 * @dev Sends arbitrary messages (and optionally tokens) to a receiver on another chain
 *      via the official CCIP Router. Fees can be paid in native gas token or LINK.
 *
 * Security notes:
 * - Only the owner can send messages / change configuration.
 * - Destination chain selectors should be validated off-chain against supported CCIP lanes.
 * - Never assume delivery is instantaneous or guaranteed in the same block.
 */
contract CCIPSender is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    error CCIPSender__InvalidRouter();
    error CCIPSender__InvalidReceiver();
    error CCIPSender__InvalidChainSelector();
    error CCIPSender__NothingToSend();
    error CCIPSender__InsufficientFee(uint256 required, uint256 provided);
    error CCIPSender__FeeTokenNotSupported();
    error CCIPSender__NativeFeeMismatch();

    event MessageSent(
        bytes32 indexed messageId,
        uint64 indexed destinationChainSelector,
        address receiver,
        string text,
        address feeToken,
        uint256 fees
    );

    event ChainSelectorAllowlistUpdated(uint64 chainSelector, bool allowed);
    event RouterUpdated(address indexed oldRouter, address indexed newRouter);

    IRouterClient private s_router;
    IERC20 private s_linkToken;

    // Optional allowlist of destination chain selectors
    mapping(uint64 => bool) public allowedDestinationChains;

    // Gas limit for the destination execution (passed in extraArgs)
    uint256 public gasLimit = 200_000;

    constructor(address router, address linkToken) Ownable(msg.sender) {
        if (router == address(0)) revert CCIPSender__InvalidRouter();
        s_router = IRouterClient(router);
        s_linkToken = IERC20(linkToken);
    }

    // =============================================================
    //                      ADMIN
    // =============================================================

    function setRouter(address router) external onlyOwner {
        if (router == address(0)) revert CCIPSender__InvalidRouter();
        address old = address(s_router);
        s_router = IRouterClient(router);
        emit RouterUpdated(old, router);
    }

    function setGasLimit(uint256 newGasLimit) external onlyOwner {
        gasLimit = newGasLimit;
    }

    function allowlistDestinationChain(uint64 chainSelector, bool allowed) external onlyOwner {
        allowedDestinationChains[chainSelector] = allowed;
        emit ChainSelectorAllowlistUpdated(chainSelector, allowed);
    }

    /**
     * @notice Withdraw any ERC20 tokens accidentally sent to this contract.
     */
    function withdrawToken(address token, address to) external onlyOwner {
        uint256 balance = IERC20(token).balanceOf(address(this));
        IERC20(token).safeTransfer(to, balance);
    }

    /**
     * @notice Withdraw native token.
     */
    function withdrawNative(address payable to) external onlyOwner {
        (bool success,) = to.call{value: address(this).balance}("");
        require(success, "native transfer failed");
    }

    // =============================================================
    //                      FEE ESTIMATION
    // =============================================================

    /**
     * @notice Estimate the fee required to send a message.
     * @param destinationChainSelector Destination chain selector
     * @param receiver Receiver address on the destination chain
     * @param text Payload string
     * @param feeToken address(0) for native, or LINK token address
     */
    function getFee(
        uint64 destinationChainSelector,
        address receiver,
        string calldata text,
        address feeToken
    ) external view returns (uint256) {
        Client.EVM2AnyMessage memory message = _buildMessage(receiver, text, feeToken, new Client.EVMTokenAmount[](0));
        return s_router.getFee(destinationChainSelector, message);
    }

    // =============================================================
    //                      SEND MESSAGE
    // =============================================================

    /**
     * @notice Send a text message to a receiver on another chain, paying fees in native token.
     */
    function sendMessagePayNative(
        uint64 destinationChainSelector,
        address receiver,
        string calldata text
    ) external payable onlyOwner nonReentrant returns (bytes32 messageId) {
        return _sendMessage(destinationChainSelector, receiver, text, address(0), new Client.EVMTokenAmount[](0));
    }

    /**
     * @notice Send a text message paying fees in LINK.
     * @dev Caller (owner) must have approved this contract for the required LINK fee.
     */
    function sendMessagePayLINK(
        uint64 destinationChainSelector,
        address receiver,
        string calldata text
    ) external onlyOwner nonReentrant returns (bytes32 messageId) {
        return _sendMessage(destinationChainSelector, receiver, text, address(s_linkToken), new Client.EVMTokenAmount[](0));
    }

    /**
     * @notice Send a message + ERC20 tokens via CCIP, paying fees in native token.
     * @dev Tokens must be approved to this contract before calling.
     */
    function sendMessageWithTokensPayNative(
        uint64 destinationChainSelector,
        address receiver,
        string calldata text,
        address token,
        uint256 amount
    ) external payable onlyOwner nonReentrant returns (bytes32 messageId) {
        if (amount == 0) revert CCIPSender__NothingToSend();

        Client.EVMTokenAmount[] memory tokenAmounts = new Client.EVMTokenAmount[](1);
        tokenAmounts[0] = Client.EVMTokenAmount({token: token, amount: amount});

        // Pull tokens into this contract then approve the router
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        IERC20(token).forceApprove(address(s_router), amount);

        return _sendMessage(destinationChainSelector, receiver, text, address(0), tokenAmounts);
    }

    // =============================================================
    //                      INTERNAL
    // =============================================================

    function _sendMessage(
        uint64 destinationChainSelector,
        address receiver,
        string calldata text,
        address feeToken,
        Client.EVMTokenAmount[] memory tokenAmounts
    ) internal returns (bytes32 messageId) {
        if (receiver == address(0)) revert CCIPSender__InvalidReceiver();
        if (!allowedDestinationChains[destinationChainSelector]) {
            // Soft check – still useful for educational allowlisting
            // In production you may rely solely on router.isChainSupported
            if (!s_router.isChainSupported(destinationChainSelector)) {
                revert CCIPSender__InvalidChainSelector();
            }
        }

        Client.EVM2AnyMessage memory message = _buildMessage(receiver, text, feeToken, tokenAmounts);

        uint256 fees = s_router.getFee(destinationChainSelector, message);

        if (feeToken == address(0)) {
            // Native fee
            if (msg.value < fees) revert CCIPSender__InsufficientFee(fees, msg.value);
            messageId = s_router.ccipSend{value: fees}(destinationChainSelector, message);
            // Refund excess native
            if (msg.value > fees) {
                (bool refunded,) = msg.sender.call{value: msg.value - fees}("");
                require(refunded, "refund failed");
            }
        } else {
            // LINK (or other fee token)
            if (feeToken != address(s_linkToken)) revert CCIPSender__FeeTokenNotSupported();
            if (msg.value != 0) revert CCIPSender__NativeFeeMismatch();
            s_linkToken.safeTransferFrom(msg.sender, address(this), fees);
            s_linkToken.forceApprove(address(s_router), fees);
            messageId = s_router.ccipSend(destinationChainSelector, message);
        }

        emit MessageSent(messageId, destinationChainSelector, receiver, text, feeToken, fees);
    }

    function _buildMessage(
        address receiver,
        string calldata text,
        address feeToken,
        Client.EVMTokenAmount[] memory tokenAmounts
    ) internal view returns (Client.EVM2AnyMessage memory) {
        return Client.EVM2AnyMessage({
            receiver: abi.encode(receiver),
            data: abi.encode(text),
            tokenAmounts: tokenAmounts,
            feeToken: feeToken,
            extraArgs: Client._argsToBytes(Client.EVMExtraArgsV1({gasLimit: gasLimit}))
        });
    }

    // =============================================================
    //                      VIEWS
    // =============================================================

    function getRouter() external view returns (address) {
        return address(s_router);
    }

    function getLinkToken() external view returns (address) {
        return address(s_linkToken);
    }

    receive() external payable {}
}
