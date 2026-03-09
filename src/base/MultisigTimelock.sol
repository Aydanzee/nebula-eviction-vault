// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IEvictionVault} from "../interfaces/IEvictionVault.sol";

abstract contract MultisigTimelock is IEvictionVault {
    uint256 public constant TIMELOCK_DURATION = 1 hours;

    address[] public owners;
    mapping(address => bool) public isOwner;

    uint256 public immutable threshold;
    uint256 public txCount;

    mapping(uint256 => mapping(address => bool)) public confirmed;
    mapping(uint256 => Transaction) internal _transactions;

    modifier onlyOwner() {
        if (!isOwner[msg.sender]) {
            revert NotOwner(msg.sender);
        }
        _;
    }

    modifier onlyVault() {
        if (msg.sender != address(this)) {
            revert OnlyVault();
        }
        _;
    }

    constructor(address[] memory initialOwners, uint256 confirmationThreshold) {
        uint256 ownerCount = initialOwners.length;
        if (ownerCount == 0) {
            revert InvalidOwners();
        }
        if (confirmationThreshold == 0 || confirmationThreshold > ownerCount) {
            revert InvalidThreshold(confirmationThreshold, ownerCount);
        }

        threshold = confirmationThreshold;

        for (uint256 i = 0; i < ownerCount; ++i) {
            address owner = initialOwners[i];
            if (owner == address(0)) {
                revert ZeroAddressOwner();
            }
            if (isOwner[owner]) {
                revert InvalidOwners();
            }

            isOwner[owner] = true;
            owners.push(owner);
        }
    }

    function submitTransaction(
        address to,
        uint256 value,
        bytes calldata data
    ) external onlyOwner returns (uint256 txId) {
        if (to == address(0)) {
            revert ZeroAddressTarget();
        }

        txId = txCount++;
        uint256 executionTime = threshold == 1 ? block.timestamp + TIMELOCK_DURATION : 0;

        _transactions[txId] = Transaction({
            to: to,
            value: value,
            data: data,
            executed: false,
            confirmations: 1,
            submissionTime: block.timestamp,
            executionTime: executionTime
        });
        confirmed[txId][msg.sender] = true;

        emit Submission(txId, msg.sender, to, value, data, executionTime);
        emit Confirmation(txId, msg.sender, 1, executionTime);
    }

    function confirmTransaction(uint256 txId) external onlyOwner {
        Transaction storage txn = _getTransactionStorage(txId);

        if (txn.executed) {
            revert AlreadyExecuted(txId);
        }
        if (confirmed[txId][msg.sender]) {
            revert AlreadyConfirmed(txId, msg.sender);
        }

        confirmed[txId][msg.sender] = true;
        txn.confirmations += 1;

        if (txn.confirmations >= threshold && txn.executionTime == 0) {
            txn.executionTime = block.timestamp + TIMELOCK_DURATION;
        }

        emit Confirmation(txId, msg.sender, txn.confirmations, txn.executionTime);
    }

    function executeTransaction(uint256 txId) external virtual returns (bytes memory result) {
        Transaction storage txn = _getTransactionStorage(txId);

        if (txn.executed) {
            revert AlreadyExecuted(txId);
        }
        if (txn.confirmations < threshold || txn.executionTime == 0) {
            revert TimelockNotReady(txId, block.timestamp, txn.executionTime);
        }
        if (block.timestamp < txn.executionTime) {
            revert TimelockNotReady(txId, block.timestamp, txn.executionTime);
        }

        txn.executed = true;
        (bool success, bytes memory returndata) = txn.to.call{value: txn.value}(txn.data);
        if (!success) {
            txn.executed = false;
            _bubbleRevertOrFail(txId, returndata);
        }

        _afterTransactionExecution();
        emit Execution(txId, msg.sender);
        return returndata;
    }

    function getTransaction(uint256 txId) public view returns (Transaction memory) {
        return _getTransactionStorage(txId);
    }

    function getOwners() external view returns (address[] memory) {
        return owners;
    }

    function _afterTransactionExecution() internal virtual;

    function _getTransactionStorage(uint256 txId) internal view returns (Transaction storage txn) {
        if (txId >= txCount) {
            revert TransactionDoesNotExist(txId);
        }

        txn = _transactions[txId];
    }

    function _bubbleRevertOrFail(uint256 txId, bytes memory revertData) private pure {
        if (revertData.length == 0) {
            revert TransactionExecutionFailed(txId);
        }

        assembly {
            revert(add(revertData, 0x20), mload(revertData))
        }
    }
}

