// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Client} from "./Client.sol";

interface IAny2EVMMessageReceiver {
    /// @notice Called by the Router to deliver a message.
    /// @param message CCIP message
    function ccipReceive(Client.Any2EVMMessage calldata message) external;
}
