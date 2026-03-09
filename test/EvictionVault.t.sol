// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {EvictionVault} from "../src/EvictionVault.sol";
import {IEvictionVault} from "../src/interfaces/IEvictionVault.sol";
import {MerkleProofLib} from "../src/libraries/MerkleProofLib.sol";
import {ForwardingDepositor, GasHeavyReceiver} from "./helpers/TestActors.sol";
import {TestBase} from "./helpers/TestBase.sol";

contract EvictionVaultTest is TestBase {
    address internal constant OWNER_ONE = address(0xA11CE);
    address internal constant OWNER_TWO = address(0xB0B);
    address internal constant OWNER_THREE = address(0xCAFE);
    address internal constant OTHER_LEAF = address(0xD00D);
    address internal constant RECOVERY = address(0xFACE);

    EvictionVault internal vault;

    function setUp() public {
        address[] memory owners = new address[](3);
        owners[0] = OWNER_ONE;
        owners[1] = OWNER_TWO;
        owners[2] = OWNER_THREE;

        vault = new EvictionVault{value: 10 ether}(owners, 2);
    }

    function testReceiveCreditsMsgSenderInsteadOfTxOrigin() public {
        vm.deal(address(this), 1 ether);

        ForwardingDepositor forwarder = new ForwardingDepositor();
        forwarder.sendToVault{value: 1 ether}(payable(address(vault)));

        assertEq(vault.balances(address(forwarder)), 1 ether, "forwarder should receive credit");
        assertEq(vault.balances(address(this)), 0, "tx.origin should not receive credit");
        assertEq(vault.totalVaultValue(), 11 ether, "vault value should increase after receive");
    }

    function testWithdrawSupportsGasHeavyReceiver() public {
        GasHeavyReceiver receiver = new GasHeavyReceiver();
        receiver.depositToVault{value: 1 ether}(IEvictionVault(address(vault)));

        receiver.withdrawFromVault(IEvictionVault(address(vault)), 1 ether);

        assertEq(vault.balances(address(receiver)), 0, "receiver balance should be debited");
        assertEq(receiver.receiveCount(), 1, "withdraw should reach receiver fallback");
        assertEq(receiver.lastValue(), 1 ether, "withdraw amount should be delivered");
        assertEq(vault.totalVaultValue(), 10 ether, "vault value should sync after withdraw");
    }

    function testClaimSupportsContractRecipient() public {
        GasHeavyReceiver claimant = new GasHeavyReceiver();
        bytes32 claimantLeaf = keccak256(
            abi.encodePacked(address(claimant), uint256(1 ether))
        );
        bytes32 otherLeaf = keccak256(abi.encodePacked(OTHER_LEAF, uint256(2 ether)));
        bytes32 root = MerkleProofLib.hashPair(claimantLeaf, otherLeaf);

        _queueAndExecute(
            abi.encodeCall(IEvictionVault.setMerkleRoot, (root))
        );

        bytes32[] memory proof = new bytes32[](1);
        proof[0] = otherLeaf;
        claimant.claimFromVault(IEvictionVault(address(vault)), proof, 1 ether);

        assertTrue(vault.claimed(address(claimant)), "claim should be recorded");
        assertEq(claimant.receiveCount(), 1, "claim should use call, not transfer");
        assertEq(claimant.lastValue(), 1 ether, "claim amount should be delivered");
        assertEq(vault.totalVaultValue(), 9 ether, "vault value should sync after claim");
    }

    function testSetMerkleRootDirectCallReverts() public {
        vm.expectRevert(IEvictionVault.OnlyVault.selector);
        vault.setMerkleRoot(keccak256("root"));
    }

    function testAdminDirectCallsRevert() public {
        vm.expectRevert(IEvictionVault.OnlyVault.selector);
        vault.pause();

        vm.expectRevert(IEvictionVault.OnlyVault.selector);
        vault.unpause();

        vm.expectRevert(IEvictionVault.OnlyVault.selector);
        vault.emergencyWithdrawAll(payable(RECOVERY));
    }

    function testMerkleRootUpdateFlowsThroughMultisigTimelock() public {
        bytes32 root = keccak256("root");
        bytes memory callData = abi.encodeCall(IEvictionVault.setMerkleRoot, (root));

        vm.expectRevert(IEvictionVault.OnlyVault.selector);
        vault.setMerkleRoot(root);

        uint256 txId = _submitAndConfirm(address(vault), 0, callData);
        IEvictionVault.Transaction memory txn = vault.getTransaction(txId);

        assertEq(
            txn.executionTime,
            block.timestamp + vault.TIMELOCK_DURATION(),
            "execution time should be set after threshold is reached"
        );

        vm.expectRevert();
        vault.executeTransaction(txId);

        vm.warp(txn.executionTime);
        vault.executeTransaction(txId);

        assertEq(vault.merkleRoot(), root, "timelocked execution should update merkle root");
        address[] memory owners = new address[](1);
        owners[0] = OWNER_ONE;

        EvictionVault singleOwnerVault = new EvictionVault(owners, 1);

        vm.prank(OWNER_ONE);
        uint256 singleOwnerTxId = singleOwnerVault.submitTransaction(
            address(singleOwnerVault),
            0,
            abi.encodeCall(IEvictionVault.pause, ())
        );

        IEvictionVault.Transaction memory singleOwnerTxn = singleOwnerVault.getTransaction(
            singleOwnerTxId
        );
        assertEq(
            singleOwnerTxn.executionTime,
            block.timestamp + singleOwnerVault.TIMELOCK_DURATION(),
            "single-owner submissions should still queue a timelock"
        );

        vm.expectRevert();
        singleOwnerVault.executeTransaction(singleOwnerTxId);

        vm.warp(singleOwnerTxn.executionTime);
        singleOwnerVault.executeTransaction(singleOwnerTxId);
        assertTrue(singleOwnerVault.paused(), "single-owner vault should pause after timelock");
    }

    function testExecuteTransactionBeforeTimelockReverts() public {
        uint256 txId = _submitAndConfirm(address(vault), 0, abi.encodeCall(IEvictionVault.pause, ()));
        IEvictionVault.Transaction memory txn = vault.getTransaction(txId);
        uint256 currentTime = block.timestamp;

        vm.expectRevert(
            abi.encodeWithSelector(
                IEvictionVault.TimelockNotReady.selector,
                txId,
                currentTime,
                txn.executionTime
            )
        );
        vault.executeTransaction(txId);

        assertEq(
            txn.executionTime,
            currentTime + vault.TIMELOCK_DURATION(),
            "execution should remain timelocked until expiry"
        );
        assertFalse(vault.paused(), "vault should remain unpaused before execution");
    }

    function testPauseAndUnpauseAreGovernedByMultisig() public {
        _queueAndExecute(abi.encodeCall(IEvictionVault.pause, ()));
        assertTrue(vault.paused(), "vault should be paused after governed action");

        _queueAndExecute(abi.encodeCall(IEvictionVault.unpause, ()));
        assertFalse(vault.paused(), "vault should be unpaused after governed action");
    }

    function testWithdrawRevertsWhilePaused() public {
        vm.deal(address(this), 1 ether);
        vault.deposit{value: 1 ether}();

        _queueAndExecute(abi.encodeCall(IEvictionVault.pause, ()));

        vm.expectRevert(IEvictionVault.VaultPaused.selector);
        vault.withdraw(1 ether);
    }

    function testClaimRevertsWhilePaused() public {
        GasHeavyReceiver claimant = new GasHeavyReceiver();
        bytes32 claimantLeaf = keccak256(
            abi.encodePacked(address(claimant), uint256(1 ether))
        );
        bytes32 otherLeaf = keccak256(abi.encodePacked(OTHER_LEAF, uint256(2 ether)));
        bytes32 root = MerkleProofLib.hashPair(claimantLeaf, otherLeaf);

        _queueAndExecute(abi.encodeCall(IEvictionVault.setMerkleRoot, (root)));
        _queueAndExecute(abi.encodeCall(IEvictionVault.pause, ()));

        bytes32[] memory proof = new bytes32[](1);
        proof[0] = otherLeaf;

        vm.expectRevert(IEvictionVault.VaultPaused.selector);
        claimant.claimFromVault(IEvictionVault(address(vault)), proof, 1 ether);
    }

    function testEmergencyWithdrawAllSweepsToRecoveryRecipient() public {
        uint256 startingBalance = address(vault).balance;

        _queueAndExecute(
            abi.encodeCall(IEvictionVault.emergencyWithdrawAll, (payable(RECOVERY)))
        );

        assertEq(address(vault).balance, 0, "vault balance should be emptied");
        assertEq(vault.totalVaultValue(), 0, "vault value should sync to zero");
        assertEq(RECOVERY.balance, startingBalance, "recovery wallet should receive all funds");
    }

    function testEmergencyWithdrawAllZeroRecipientReverts() public {
        uint256 txId = _submitAndConfirm(
            address(vault),
            0,
            abi.encodeCall(IEvictionVault.emergencyWithdrawAll, (payable(address(0))))
        );
        IEvictionVault.Transaction memory txn = vault.getTransaction(txId);

        vm.warp(txn.executionTime);
        vm.expectRevert(IEvictionVault.ZeroAddressRecipient.selector);
        vault.executeTransaction(txId);

        assertEq(address(vault).balance, 10 ether, "vault balance should remain intact");
        assertEq(vault.totalVaultValue(), 10 ether, "vault value should remain intact");
    }

    function _queueAndExecute(bytes memory callData) internal {
        uint256 txId = _submitAndConfirm(address(vault), 0, callData);
        IEvictionVault.Transaction memory txn = vault.getTransaction(txId);
        vm.warp(txn.executionTime);
        vault.executeTransaction(txId);
    }

    function _submitAndConfirm(
        address to,
        uint256 value,
        bytes memory callData
    ) internal returns (uint256 txId) {
        vm.prank(OWNER_ONE);
        txId = vault.submitTransaction(to, value, callData);

        vm.prank(OWNER_TWO);
        vault.confirmTransaction(txId);
    }
}
