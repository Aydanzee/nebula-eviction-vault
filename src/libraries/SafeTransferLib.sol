// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IEvictionVault} from "../interfaces/IEvictionVault.sol";

library SafeTransferLib {
    function sendValue(address payable recipient, uint256 amount) internal {
        (bool success, ) = recipient.call{value: amount}("");
        if (!success) {
            revert IEvictionVault.EtherTransferFailed(recipient, amount);
        }
    }
}

