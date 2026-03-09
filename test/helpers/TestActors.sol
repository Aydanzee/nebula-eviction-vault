// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IEvictionVault} from "../../src/interfaces/IEvictionVault.sol";

contract ForwardingDepositor {
    function sendToVault(address payable vault) external payable {
        (bool success, ) = vault.call{value: msg.value}("");
        require(success, "FORWARD_FAILED");
    }
}

contract GasHeavyReceiver {
    uint256 public receiveCount;
    uint256 public lastValue;

    receive() external payable {
        receiveCount += 1;
        lastValue = msg.value;
    }

    function depositToVault(IEvictionVault vault) external payable {
        vault.deposit{value: msg.value}();
    }

    function withdrawFromVault(IEvictionVault vault, uint256 amount) external {
        vault.withdraw(amount);
    }

    function claimFromVault(
        IEvictionVault vault,
        bytes32[] calldata proof,
        uint256 amount
    ) external {
        vault.claim(proof, amount);
    }
}

