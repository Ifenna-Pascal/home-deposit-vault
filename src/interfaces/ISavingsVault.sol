// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title ISavingsVault
/// @notice Shared types, events and errors for SavingsVault.
/// @dev External function signatures are added here as each function is built.
interface ISavingsVault {
    /*//////////////////////////////////////////////////////////////
                                 ENUMS
    //////////////////////////////////////////////////////////////*/

    /// @notice Stored on a plan. What has happened to it.
    enum PlanState {
        Active, // saving in progress
        Exited, // left early (paid the fee)
        Closed // withdrew at/after maturity (or bought shares)
    }

    /// @notice Computed in a view, never stored. How the plan looks right now.
    enum PlanStatus {
        NotStarted,
        OnTrack,
        Late,
        Funded,
        Exited,
        Closed
    }

    /*//////////////////////////////////////////////////////////////
                                STRUCTS
    //////////////////////////////////////////////////////////////*/

    /// @dev Fields are ordered so small types pack into shared storage slots.
    struct Program {
        // slot 1: 20 + 4 + 4 + 2 + 2 = 32 bytes
        IERC20 token;
        uint32 installmentInterval; // seconds, 1 day to 90 days
        uint32 graceSeconds; // <= installmentInterval
        uint16 installmentCount; // 1 to 60
        uint16 earlyExitFeeBps; // max 1000 (10%)
        // slot 2: 8 + 8 + 8 + 1 = 25 bytes
        uint64 enrollmentEnd; // no new plans after this
        uint64 startTime; // installment #1 begins; >= enrollmentEnd
        uint64 maturityTime; // DERIVED: startTime + interval * count
        bool finalized; // set once after maturity
        // remaining slots
        string name;
        uint256 minTarget;
        uint256 maxTarget;
        uint256 bonusPool; // early-exit fees collected
        uint256 fundedPrincipal; // sum of targets of active, funded plans
        uint256 frozenBonus; // snapshot of bonusPool at finalize
        uint256 frozenFundedPrincipal; // snapshot of fundedPrincipal at finalize
    }

    struct Plan {
        // slot 1: 20 + 8 + 1 = 29 bytes
        address owner;
        uint64 lastDepositAt;
        PlanState state;
        // remaining slots
        uint256 programId;
        uint256 groupId; // 0 = no group
        uint256 target; // fixed at creation
        uint256 deposited; // principal currently held
    }

    struct Group {
        address creator;
        uint8 memberCount; // max MAX_GROUP_SIZE
        string name;
        uint256[] planIds; // bounded by MAX_GROUP_SIZE, safe to read
    }

    /// @notice Inputs for createProgram. maturityTime is derived, never an input.
    struct CreateProgramParams {
        IERC20 token;
        string name;
        uint64 enrollmentEnd;
        uint64 startTime;
        uint16 installmentCount;
        uint32 installmentInterval;
        uint32 graceSeconds;
        uint16 earlyExitFeeBps;
        uint256 minTarget;
        uint256 maxTarget;
    }

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event TokenAllowed(address indexed token, bool allowed);

    /// @dev Kept small on purpose (a 12-field event hits "stack too deep"). Indexers read the full
    ///      program with getProgram(programId).
    event ProgramCreated(
        uint256 indexed programId, address indexed token, string name, uint64 startTime, uint64 maturityTime
    );

    event PlanOpened(
        uint256 indexed planId, uint256 indexed programId, address indexed saver, uint256 target, uint256 groupId
    );

    event Deposited(
        uint256 indexed planId, uint256 indexed programId, address indexed saver, uint256 amount, uint256 totalDeposited
    );

    event ExitedEarly(
        uint256 indexed planId, uint256 indexed programId, address indexed saver, uint256 refund, uint256 fee
    );

    event ProgramFinalized(uint256 indexed programId, uint256 frozenBonus, uint256 frozenFundedPrincipal);

    event Withdrawn(
        uint256 indexed planId, uint256 indexed programId, address indexed saver, uint256 principal, uint256 bonus
    );

    event GroupCreated(uint256 indexed groupId, address indexed creator, string name);
    event MemberInvited(uint256 indexed groupId, address indexed user, address indexed inviter);
    event MemberJoined(uint256 indexed groupId, address indexed user);
    event MemberLeft(uint256 indexed groupId, address indexed user);

    event SaleApprovalSet(address indexed sale, bool allowed);
    event SharesBought(
        uint256 indexed planId,
        address indexed sale,
        uint256 indexed propertyId,
        uint256 shares,
        uint256 cost,
        uint256 refundedLeftover
    );

    event UnclaimedBonusSwept(uint256 indexed programId, address indexed to, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error NotPlanOwner();
    error ProgramNotFound();
    error PlanNotFound();
    error EnrollmentClosed();
    error TargetOutOfRange();
    error AlreadyHasPlan();
    error PlanNotActive();
    error ZeroAmount();
    error ExceedsTarget();
    error ProgramEnded();
    error NotMatured();
    error AlreadyFinalized();
    error TokenNotAllowed();
    error InvalidProgramParams();
    error GroupFull();
    error NotGroupMember();
    error NotInvited();
    error ZeroAddress();
    error GroupNotFound();
    error AlreadyMember();
    error ActivePlanInGroup();
    error EmptyName();
    error NotFinalized();
    error BonusStillOwed();
    error NothingToSweep();
    error SaleNotApproved();
    error BuyerNotApproved();
    error MaxCostExceedsAvailable();
    error ZeroShares();
    error SaleMisbehaved();

    /*//////////////////////////////////////////////////////////////
                               FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    // --- admin ---
    function setTokenAllowed(address token, bool allowed) external;
    function createProgram(CreateProgramParams calldata params) external returns (uint256 programId);
    function pauseDeposits() external;
    function unpauseDeposits() external;
    function sweepUnclaimedBonus(uint256 programId) external;

    // --- plans ---
    function openPlan(uint256 programId, uint256 target, uint256 groupId) external returns (uint256 planId);
    function deposit(uint256 planId, uint256 amount) external;

    // --- stage 3: buy shares with savings ---
    function setApprovedSale(address sale, bool allowed) external;
    function buyShares(uint256 planId, address sale, uint256 propertyId, uint256 shares, uint256 maxCost) external;

    // --- leaving early ---
    function exitEarly(uint256 planId) external;

    // --- maturity ---
    function finalizeProgram(uint256 programId) external;
    function withdraw(uint256 planId) external;

    // --- groups ---
    function createGroup(string calldata name) external returns (uint256 groupId);
    function inviteToGroup(uint256 groupId, address user) external;
    function acceptInvite(uint256 groupId) external;
    function leaveGroup(uint256 groupId) external;

    // --- views ---
    function getProgram(uint256 programId) external view returns (Program memory);
    function getPlan(uint256 planId) external view returns (Plan memory);
    function getGroup(uint256 groupId) external view returns (Group memory);
    function planStatus(uint256 planId) external view returns (PlanStatus);
    function expectedByNow(uint256 planId) external view returns (uint256);
    function previewExitRefund(uint256 planId) external view returns (uint256 refund, uint256 fee);
    function previewMaturityPayout(uint256 planId) external view returns (uint256 principal, uint256 bonus);
    function getUserPlanIds(address user, uint256 offset, uint256 limit) external view returns (uint256[] memory);
    function getGroupProgress(uint256 groupId)
        external
        view
        returns (
            uint256 totalTarget,
            uint256 totalDeposited,
            uint256[] memory planIds,
            address[] memory planOwners,
            PlanStatus[] memory statuses
        );
}
