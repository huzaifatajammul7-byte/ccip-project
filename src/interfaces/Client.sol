// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title Client
 * @notice Library matching the official Chainlink CCIP Client types.
 */
library Client {
    /// @dev Any2EVMMessage is used for messages received by the receiver.
    struct Any2EVMMessage {
        bytes32 messageId;
        uint64 sourceChainSelector;
        bytes sender;
        bytes data;
        EVMTokenAmount[] destTokenAmounts;
    }

    /// @dev EVM2AnyMessage is used for messages sent via the router.
    struct EVM2AnyMessage {
        bytes receiver; // abi.encode(address) for EVM destinations
        bytes data;
        EVMTokenAmount[] tokenAmounts;
        address feeToken; // address(0) for native
        bytes extraArgs;
    }

    struct EVMTokenAmount {
        address token;
        uint256 amount;
    }

    // bytes4(keccak256("CCIP EVMExtraArgsV1"))
    bytes4 public constant EVM_EXTRA_ARGS_V1_TAG = 0x97a657c9;

    struct EVMExtraArgsV1 {
        uint256 gasLimit;
    }

    function _argsToBytes(EVMExtraArgsV1 memory extraArgs) internal pure returns (bytes memory bts) {
        return abi.encodeWithSelector(EVM_EXTRA_ARGS_V1_TAG, extraArgs);
    }
}
