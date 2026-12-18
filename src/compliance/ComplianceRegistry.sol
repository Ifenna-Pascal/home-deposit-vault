// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {IComplianceRegistry} from "../interfaces/IComplianceRegistry.sol";

/// @title ComplianceRegistry
/// @notice A stand-in for ID checks. A real deployment would be run by a licensed provider.
/// @dev The verifier can approve/remove/freeze wallets. It can never mint shares or move funds.
contract ComplianceRegistry is IComplianceRegistry, Ownable2Step {
    uint256 public constant MAX_BATCH = 100;

    address public verifier;
    mapping(address user => uint64) public approvedUntil;
    mapping(address user => bool) public frozen;

    event VerifierSet(address indexed verifier);
    event ApprovalSet(address indexed user, uint64 until);
    event FrozenSet(address indexed user, bool frozen);

    error NotVerifier();
    error InvalidExpiry();
    error ZeroAddress();
    error BatchTooLarge();

    modifier onlyVerifier() {
        if (msg.sender != verifier) revert NotVerifier();
        _;
    }

    constructor(address initialOwner) Ownable(initialOwner) {}

    /// @notice Owner assigns the verifier. Ownership itself is two-step (Ownable2Step).
    function setVerifier(address newVerifier) external onlyOwner {
        if (newVerifier == address(0)) revert ZeroAddress();
        verifier = newVerifier;
        emit VerifierSet(newVerifier);
    }

    /// @param until Expiry timestamp in the future, or 0 to remove the approval.
    function setApproved(address user, uint64 until) external onlyVerifier {
        _setApproved(user, until);
    }

    function setApprovedBatch(address[] calldata users, uint64 until) external onlyVerifier {
        if (users.length > MAX_BATCH) revert BatchTooLarge();
        for (uint256 i = 0; i < users.length; i++) {
            _setApproved(users[i], until);
        }
    }

    function setFrozen(address user, bool isFrozen_) external onlyVerifier {
        if (user == address(0)) revert ZeroAddress();
        frozen[user] = isFrozen_;
        emit FrozenSet(user, isFrozen_);
    }

    /// @inheritdoc IComplianceRegistry
    function isApproved(address user) external view override returns (bool) {
        return approvedUntil[user] > block.timestamp && !frozen[user];
    }

    /// @inheritdoc IComplianceRegistry
    function isFrozen(address user) external view override returns (bool) {
        return frozen[user];
    }

    function _setApproved(address user, uint64 until) internal {
        if (user == address(0)) revert ZeroAddress();
        if (until != 0 && until <= block.timestamp) revert InvalidExpiry();
        approvedUntil[user] = until;
        emit ApprovalSet(user, until);
    }
}
