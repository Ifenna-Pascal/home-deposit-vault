// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {ISavingsVault} from "./interfaces/ISavingsVault.sol";
import {ScheduleLib} from "./libraries/ScheduleLib.sol";
import {IShareSale} from "./interfaces/IShareSale.sol";

contract SavingsVault is ISavingsVault, Ownable2Step, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    /*//////////////////////////////////////////////////////////////
                               CONSTANTS
    //////////////////////////////////////////////////////////////*/

    uint256 public constant MAX_FEE_BPS = 1000; // 10%
    uint8 public constant MAX_GROUP_SIZE = 5;
    uint256 public constant BPS = 10_000; // 100%

    uint16 public constant MAX_INSTALLMENTS = 60;
    uint32 public constant MIN_INTERVAL = 1 days;
    uint32 public constant MAX_INTERVAL = 90 days;

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    mapping(uint256 programId => Program) internal programs;
    mapping(uint256 planId => Plan) internal plans;
    mapping(uint256 groupId => Group) internal groups;

    mapping(uint256 groupId => mapping(address user => bool)) public isGroupMember;
    mapping(uint256 groupId => mapping(address user => bool)) public isInvited;

    mapping(address user => uint256[]) internal userPlanIds;
    /// @dev One plan per user per program. 0 means "none".
    mapping(address user => mapping(uint256 programId => uint256 planId)) public planOfUserInProgram;

    mapping(address token => bool) public allowedTokens;

    /// @dev Stage 3: sale contracts users may spend their matured savings on. THE one trust point of the vault.
    mapping(address sale => bool) public approvedSales;

    /// @dev Ids start at 1 so that 0 can mean "none / does not exist".
    uint256 public nextProgramId = 1;
    uint256 public nextPlanId = 1;
    uint256 public nextGroupId = 1;

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(address initialOwner) Ownable(initialOwner) {}

    /*//////////////////////////////////////////////////////////////
                                 ADMIN
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc ISavingsVault
    function setTokenAllowed(address token, bool allowed) external override onlyOwner {
        if (token == address(0)) revert ZeroAddress();
        allowedTokens[token] = allowed;
        emit TokenAllowed(token, allowed);
    }

    /// @inheritdoc ISavingsVault
    /// @dev A program is immutable once created: there is deliberately no update function.
    function createProgram(CreateProgramParams calldata p) external override onlyOwner returns (uint256 programId) {
        if (!allowedTokens[address(p.token)]) revert TokenNotAllowed();

        if (
            p.enrollmentEnd > p.startTime || p.startTime <= block.timestamp || p.installmentCount == 0
                || p.installmentCount > MAX_INSTALLMENTS || p.installmentInterval < MIN_INTERVAL
                || p.installmentInterval > MAX_INTERVAL || p.graceSeconds > p.installmentInterval
                || p.earlyExitFeeBps > MAX_FEE_BPS || p.minTarget == 0 || p.minTarget > p.maxTarget
        ) revert InvalidProgramParams();

        // Derived, never an input. Widen to uint64 BEFORE multiplying so it cannot overflow the small types.
        uint64 maturityTime = p.startTime + uint64(p.installmentInterval) * uint64(p.installmentCount);

        programId = nextProgramId++;

        Program storage prog = programs[programId];
        prog.token = p.token;
        prog.name = p.name;
        prog.enrollmentEnd = p.enrollmentEnd;
        prog.startTime = p.startTime;
        prog.installmentCount = p.installmentCount;
        prog.installmentInterval = p.installmentInterval;
        prog.graceSeconds = p.graceSeconds;
        prog.maturityTime = maturityTime;
        prog.earlyExitFeeBps = p.earlyExitFeeBps;
        prog.minTarget = p.minTarget;
        prog.maxTarget = p.maxTarget;
        // bonusPool, fundedPrincipal, frozen* and finalized start at zero/false.

        emit ProgramCreated(programId, address(p.token), p.name, p.startTime, maturityTime);
    }

    /// @notice Pauses ONLY openPlan and deposit. Exits and withdrawals are never paused.
    function pauseDeposits() external override onlyOwner {
        _pause();
    }

    function unpauseDeposits() external override onlyOwner {
        _unpause();
    }

    /// @notice Sends a finalized program's bonus pool to the owner, but ONLY when no plan qualified for it.
    /// @dev Trust assumption (documented in the README): this moves early-exit PENALTY FEES that would
    ///      otherwise be stranded forever. It can never touch any user's principal, and it reverts if even
    ///      one funded plan exists, because then the pool is owed to savers.
    function sweepUnclaimedBonus(uint256 programId) external override onlyOwner nonReentrant {
        Program storage prog = _getProgram(programId);
        if (!prog.finalized) revert NotFinalized();
        if (prog.frozenFundedPrincipal != 0) revert BonusStillOwed();

        uint256 amount = prog.frozenBonus;
        if (amount == 0) revert NothingToSweep();

        prog.frozenBonus = 0;
        prog.bonusPool = 0;

        emit UnclaimedBonusSwept(programId, owner(), amount);
        prog.token.safeTransfer(owner(), amount);
    }

    /*//////////////////////////////////////////////////////////////
                                 PLANS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc ISavingsVault
    function openPlan(uint256 programId, uint256 target, uint256 groupId)
        external
        override
        whenNotPaused
        returns (uint256 planId)
    {
        Program storage prog = _getProgram(programId);
        if (block.timestamp > prog.enrollmentEnd) revert EnrollmentClosed();
        if (target < prog.minTarget || target > prog.maxTarget) revert TargetOutOfRange();
        if (planOfUserInProgram[msg.sender][programId] != 0) revert AlreadyHasPlan();

        if (groupId != 0) {
            if (!isGroupMember[groupId][msg.sender]) revert NotGroupMember();
            // Group plan lists are capped so every group read stays bounded.
            if (groups[groupId].planIds.length >= MAX_GROUP_SIZE) revert GroupFull();
        }

        planId = nextPlanId++;

        Plan storage plan = plans[planId];
        plan.owner = msg.sender;
        plan.programId = programId;
        plan.groupId = groupId;
        plan.target = target;
        plan.state = PlanState.Active;

        planOfUserInProgram[msg.sender][programId] = planId;
        userPlanIds[msg.sender].push(planId);
        if (groupId != 0) groups[groupId].planIds.push(planId);

        emit PlanOpened(planId, programId, msg.sender, target, groupId);
    }

    /// @inheritdoc ISavingsVault
    function deposit(uint256 planId, uint256 amount) external override whenNotPaused nonReentrant {
        Plan storage plan = _getPlan(planId);
        if (plan.owner != msg.sender) revert NotPlanOwner();
        if (plan.state != PlanState.Active) revert PlanNotActive();
        if (amount == 0) revert ZeroAmount();

        Program storage prog = programs[plan.programId];
        if (block.timestamp >= prog.maturityTime) revert ProgramEnded();

        // deposited <= target always holds, so this subtraction cannot underflow.
        if (amount > plan.target - plan.deposited) revert ExceedsTarget();

        // Effects
        uint256 newDeposited = plan.deposited + amount;
        plan.deposited = newDeposited;
        plan.lastDepositAt = uint64(block.timestamp);
        if (newDeposited == plan.target) prog.fundedPrincipal += plan.target;

        emit Deposited(planId, plan.programId, msg.sender, amount, newDeposited);

        // Interaction
        prog.token.safeTransferFrom(msg.sender, address(this), amount);
    }

    /*//////////////////////////////////////////////////////////////
                              LEAVING EARLY
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc ISavingsVault
    function exitEarly(uint256 planId) external override nonReentrant {
        Plan storage plan = _getPlan(planId);
        if (plan.owner != msg.sender) revert NotPlanOwner();
        if (plan.state != PlanState.Active) revert PlanNotActive();

        Program storage prog = programs[plan.programId];
        if (block.timestamp >= prog.maturityTime) revert ProgramEnded();

        uint256 deposited = plan.deposited;
        uint256 fee = (deposited * prog.earlyExitFeeBps) / BPS;
        uint256 refund = deposited - fee;

        // Effects
        bool wasFunded = deposited == plan.target;
        plan.deposited = 0;
        plan.state = PlanState.Exited;
        if (wasFunded) prog.fundedPrincipal -= plan.target;
        prog.bonusPool += fee;

        emit ExitedEarly(planId, plan.programId, msg.sender, refund, fee);

        // Interaction
        if (refund > 0) prog.token.safeTransfer(msg.sender, refund);
    }

    /*//////////////////////////////////////////////////////////////
                                MATURITY
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc ISavingsVault
    function finalizeProgram(uint256 programId) external override {
        Program storage prog = _getProgram(programId);
        if (block.timestamp < prog.maturityTime) revert NotMatured();
        if (prog.finalized) revert AlreadyFinalized();
        _finalize(prog, programId);
    }

    /// @inheritdoc ISavingsVault
    function withdraw(uint256 planId) external override nonReentrant {
        Plan storage plan = _getPlan(planId);
        if (plan.owner != msg.sender) revert NotPlanOwner();
        if (plan.state != PlanState.Active) revert PlanNotActive();

        Program storage prog = programs[plan.programId];
        if (block.timestamp < prog.maturityTime) revert NotMatured();
        if (!prog.finalized) _finalize(prog, plan.programId);

        uint256 principal = plan.deposited;
        uint256 bonus = _bonusOf(prog, plan);

        // Effects
        plan.deposited = 0;
        plan.state = PlanState.Closed;

        emit Withdrawn(planId, plan.programId, msg.sender, principal, bonus);

        // Interaction
        uint256 total = principal + bonus;
        if (total > 0) prog.token.safeTransfer(msg.sender, total);
    }

    /*//////////////////////////////////////////////////////////////
                    STAGE 3: BUY SHARES WITH SAVINGS
    //////////////////////////////////////////////////////////////*/

    /// @notice Approves a sale contract for buyShares. This is the vault's one trust point: keep the list tiny
    ///         and reviewed. (A production version should add a timelock before approval takes effect.)
    function setApprovedSale(address sale, bool allowed) external override onlyOwner {
        if (sale == address(0)) revert ZeroAddress();
        approvedSales[sale] = allowed;
        emit SaleApprovalSet(sale, allowed);
    }

    /// @notice At/after maturity, spend principal + bonus on property shares in ONE transaction.
    ///         Shares go to the plan owner; any leftover is refunded to the plan owner. All or nothing.
    function buyShares(uint256 planId, address sale, uint256 propertyId, uint256 shares, uint256 maxCost)
        external
        override
        nonReentrant
    {
        // 1. caller + state
        Plan storage plan = _getPlan(planId);
        if (plan.owner != msg.sender) revert NotPlanOwner();
        if (plan.state != PlanState.Active) revert PlanNotActive();
        if (shares == 0) revert ZeroShares();

        // 2. maturity (bonus must be final)
        Program storage prog = programs[plan.programId];
        if (block.timestamp < prog.maturityTime) revert NotMatured();
        if (!prog.finalized) _finalize(prog, plan.programId);

        // 3. approved sale only
        if (!approvedSales[sale]) revert SaleNotApproved();

        // 4. compliance (nicer error than a revert deep inside the share transfer)
        if (!IShareSale(sale).registry().isApproved(msg.sender)) revert BuyerNotApproved();

        // 5. spending limit
        uint256 available = plan.deposited + _bonusOf(prog, plan);
        if (maxCost > available) revert MaxCostExceedsAvailable();

        // 6. effects BEFORE any external call
        plan.deposited = 0;
        plan.state = PlanState.Closed;

        // 7-9. approve exactly maxCost, buy, reset approval
        IERC20 token = prog.token;
        uint256 balanceBefore = token.balanceOf(address(this));
        token.forceApprove(sale, maxCost);
        uint256 cost = IShareSale(sale).purchaseFor(propertyId, msg.sender, shares, maxCost);
        token.forceApprove(sale, 0);

        // 10. guard against a misbehaving sale contract
        if (cost > maxCost || balanceBefore - token.balanceOf(address(this)) != cost) revert SaleMisbehaved();

        // 11. leftover to the owner
        uint256 leftover = available - cost;
        emit SharesBought(planId, sale, propertyId, shares, cost, leftover);
        if (leftover > 0) token.safeTransfer(msg.sender, leftover);
    }

    /*//////////////////////////////////////////////////////////////
                                 GROUPS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc ISavingsVault
    function createGroup(string calldata name) external override returns (uint256 groupId) {
        if (bytes(name).length == 0) revert EmptyName();

        groupId = nextGroupId++;
        Group storage group = groups[groupId];
        group.creator = msg.sender;
        group.name = name;
        group.memberCount = 1;
        isGroupMember[groupId][msg.sender] = true;

        emit GroupCreated(groupId, msg.sender, name);
        emit MemberJoined(groupId, msg.sender);
    }

    /// @inheritdoc ISavingsVault
    function inviteToGroup(uint256 groupId, address user) external override {
        Group storage group = _getGroup(groupId);
        if (!isGroupMember[groupId][msg.sender]) revert NotGroupMember();
        if (group.memberCount >= MAX_GROUP_SIZE) revert GroupFull();
        if (isGroupMember[groupId][user]) revert AlreadyMember();
        if (user == address(0)) revert ZeroAddress();

        isInvited[groupId][user] = true;
        emit MemberInvited(groupId, user, msg.sender);
    }

    /// @inheritdoc ISavingsVault
    function acceptInvite(uint256 groupId) external override {
        Group storage group = _getGroup(groupId);
        if (!isInvited[groupId][msg.sender]) revert NotInvited();
        if (group.memberCount >= MAX_GROUP_SIZE) revert GroupFull();

        isInvited[groupId][msg.sender] = false;
        isGroupMember[groupId][msg.sender] = true;
        group.memberCount += 1;

        emit MemberJoined(groupId, msg.sender);
    }

    /// @inheritdoc ISavingsVault
    function leaveGroup(uint256 groupId) external override {
        Group storage group = _getGroup(groupId);
        if (!isGroupMember[groupId][msg.sender]) revert NotGroupMember();

        // Bounded loop: a group never holds more than MAX_GROUP_SIZE plans.
        uint256 n = group.planIds.length;
        for (uint256 i = 0; i < n; i++) {
            Plan storage p = plans[group.planIds[i]];
            if (p.owner == msg.sender && p.state == PlanState.Active) revert ActivePlanInGroup();
        }

        isGroupMember[groupId][msg.sender] = false;
        group.memberCount -= 1;

        emit MemberLeft(groupId, msg.sender);
    }

    /*//////////////////////////////////////////////////////////////
                                 VIEWS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc ISavingsVault
    function getProgram(uint256 programId) external view override returns (Program memory) {
        return _getProgram(programId);
    }

    /// @inheritdoc ISavingsVault
    function getPlan(uint256 planId) external view override returns (Plan memory) {
        return _getPlan(planId);
    }

    /// @inheritdoc ISavingsVault
    function getGroup(uint256 groupId) external view override returns (Group memory) {
        return _getGroup(groupId);
    }

    /// @inheritdoc ISavingsVault
    function planStatus(uint256 planId) public view override returns (PlanStatus) {
        Plan storage plan = _getPlan(planId);
        return _statusOf(plan);
    }

    /// @inheritdoc ISavingsVault
    function expectedByNow(uint256 planId) external view override returns (uint256) {
        Plan storage plan = _getPlan(planId);
        Program storage prog = programs[plan.programId];
        return ScheduleLib.expectedBy(
            plan.target, prog.startTime, prog.installmentInterval, prog.installmentCount, block.timestamp
        );
    }

    /// @inheritdoc ISavingsVault
    function previewExitRefund(uint256 planId) external view override returns (uint256 refund, uint256 fee) {
        Plan storage plan = _getPlan(planId);
        if (plan.state != PlanState.Active) return (0, 0);
        fee = (plan.deposited * programs[plan.programId].earlyExitFeeBps) / BPS;
        refund = plan.deposited - fee;
    }

    /// @notice What a withdrawal would pay now. Before finalize this is a PREVIEW using live numbers.
    function previewMaturityPayout(uint256 planId)
        external
        view
        override
        returns (uint256 principal, uint256 bonus)
    {
        Plan storage plan = _getPlan(planId);
        if (plan.state != PlanState.Active) return (0, 0);
        Program storage prog = programs[plan.programId];

        principal = plan.deposited;

        uint256 pool = prog.finalized ? prog.frozenBonus : prog.bonusPool;
        uint256 funded = prog.finalized ? prog.frozenFundedPrincipal : prog.fundedPrincipal;
        if (funded != 0 && plan.deposited == plan.target) bonus = (pool * plan.target) / funded;
    }

    /// @inheritdoc ISavingsVault
    function getUserPlanIds(address user, uint256 offset, uint256 limit)
        external
        view
        override
        returns (uint256[] memory page)
    {
        uint256[] storage all = userPlanIds[user];
        uint256 total = all.length;
        if (offset >= total || limit == 0) return new uint256[](0);

        // Clamp the page size BEFORE adding, so a huge `limit` cannot overflow.
        uint256 remaining = total - offset;
        uint256 count = limit > remaining ? remaining : limit;

        page = new uint256[](count);
        for (uint256 i = 0; i < count; i++) {
            page[i] = all[offset + i];
        }
    }

    /// @inheritdoc ISavingsVault
    function getGroupProgress(uint256 groupId)
        external
        view
        override
        returns (
            uint256 totalTarget,
            uint256 totalDeposited,
            uint256[] memory planIds,
            address[] memory planOwners,
            PlanStatus[] memory statuses
        )
    {
        Group storage group = _getGroup(groupId);
        uint256 n = group.planIds.length; // <= MAX_GROUP_SIZE
        planIds = new uint256[](n);
        planOwners = new address[](n);
        statuses = new PlanStatus[](n);

        for (uint256 i = 0; i < n; i++) {
            uint256 id = group.planIds[i];
            Plan storage plan = plans[id];
            planIds[i] = id;
            planOwners[i] = plan.owner;
            statuses[i] = _statusOf(plan);
            totalTarget += plan.target;
            totalDeposited += plan.deposited;
        }
    }

    /*//////////////////////////////////////////////////////////////
                               INTERNALS
    //////////////////////////////////////////////////////////////*/

    function _getProgram(uint256 programId) internal view returns (Program storage) {
        if (programId == 0 || programId >= nextProgramId) revert ProgramNotFound();
        return programs[programId];
    }

    function _getPlan(uint256 planId) internal view returns (Plan storage) {
        if (planId == 0 || planId >= nextPlanId) revert PlanNotFound();
        return plans[planId];
    }

    function _getGroup(uint256 groupId) internal view returns (Group storage) {
        if (groupId == 0 || groupId >= nextGroupId) revert GroupNotFound();
        return groups[groupId];
    }

    function _finalize(Program storage prog, uint256 programId) internal {
        prog.frozenBonus = prog.bonusPool;
        prog.frozenFundedPrincipal = prog.fundedPrincipal;
        prog.finalized = true;
        emit ProgramFinalized(programId, prog.frozenBonus, prog.frozenFundedPrincipal);
    }

    /// @dev bonus = frozenBonus * target / frozenFundedPrincipal, only for a funded plan. Rounds down.
    function _bonusOf(Program storage prog, Plan storage plan) internal view returns (uint256) {
        if (prog.frozenFundedPrincipal == 0) return 0;
        if (plan.deposited != plan.target) return 0;
        return (prog.frozenBonus * plan.target) / prog.frozenFundedPrincipal;
    }

    function _statusOf(Plan storage plan) internal view returns (PlanStatus) {
        if (plan.state == PlanState.Exited) return PlanStatus.Exited;
        if (plan.state == PlanState.Closed) return PlanStatus.Closed;
        if (plan.deposited == plan.target) return PlanStatus.Funded;

        Program storage prog = programs[plan.programId];
        if (block.timestamp < prog.startTime) return PlanStatus.NotStarted;

        uint256 required = ScheduleLib.requiredBy(
            plan.target,
            prog.startTime,
            prog.installmentInterval,
            prog.installmentCount,
            prog.graceSeconds,
            block.timestamp
        );
        return plan.deposited >= required ? PlanStatus.OnTrack : PlanStatus.Late;
    }
}
