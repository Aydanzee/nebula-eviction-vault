// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MultisigTimelock} from "./base/MultisigTimelock.sol";
import {ReentrancyGuard} from "./base/ReentrancyGuard.sol";
import {ECDSALib} from "./libraries/ECDSALib.sol";
import {MerkleProofLib} from "./libraries/MerkleProofLib.sol";
import {SafeTransferLib} from "./libraries/SafeTransferLib.sol";

contract EvictionVault is MultisigTimelock, ReentrancyGuard {
    mapping(address => uint256) public balances;
    mapping(address => bool) public claimed;

    bytes32 public merkleRoot;
    bool public paused;
    uint256 public totalVaultValue;

    constructor(
        address[] memory initialOwners,
        uint256 confirmationThreshold
    ) payable MultisigTimelock(initialOwners, confirmationThreshold) {
        _syncVaultValue();
    }

    receive() external payable {
        _creditDeposit(msg.sender, msg.value);
    }

    function deposit() external payable {
        _creditDeposit(msg.sender, msg.value);
    }

    function withdraw(uint256 amount) external nonReentrant {
        if (paused) {
            revert VaultPaused();
        }

        uint256 accountBalance = balances[msg.sender];
        if (accountBalance < amount) {
            revert InsufficientBalance(msg.sender, amount, accountBalance);
        }

        balances[msg.sender] = accountBalance - amount;
        SafeTransferLib.sendValue(payable(msg.sender), amount);
        _syncVaultValue();

        emit Withdrawal(msg.sender, amount);
    }

    function setMerkleRoot(bytes32 root) external onlyVault {
        merkleRoot = root;
        emit MerkleRootSet(root);
    }

    function claim(bytes32[] calldata proof, uint256 amount) external nonReentrant {
        if (paused) {
            revert VaultPaused();
        }
        if (claimed[msg.sender]) {
            revert ClaimAlreadyMade(msg.sender);
        }

        bytes32 leaf = keccak256(abi.encodePacked(msg.sender, amount));
        if (!MerkleProofLib.verifyCalldata(proof, merkleRoot, leaf)) {
            revert InvalidProof();
        }

        claimed[msg.sender] = true;
        SafeTransferLib.sendValue(payable(msg.sender), amount);
        _syncVaultValue();

        emit Claim(msg.sender, amount);
    }

    function emergencyWithdrawAll(address payable recipient) external onlyVault nonReentrant {
        if (recipient == address(0)) {
            revert ZeroAddressRecipient();
        }

        uint256 amount = address(this).balance;
        SafeTransferLib.sendValue(recipient, amount);
        _syncVaultValue();

        emit EmergencyWithdrawal(recipient, amount);
    }

    function pause() external onlyVault {
        paused = true;
        emit PauseStateChanged(true);
    }

    function unpause() external onlyVault {
        paused = false;
        emit PauseStateChanged(false);
    }

    function verifySignature(
        address signer,
        bytes32 messageHash,
        bytes memory signature
    ) external pure returns (bool) {
        (address recovered, bool success) = ECDSALib.tryRecover(messageHash, signature);
        return success && recovered == signer;
    }

    function _afterTransactionExecution() internal override {
        _syncVaultValue();
    }

    function _creditDeposit(address depositor, uint256 amount) private {
        balances[depositor] += amount;
        _syncVaultValue();

        emit Deposit(depositor, amount);
    }

    function _syncVaultValue() private {
        totalVaultValue = address(this).balance;
    }
}
