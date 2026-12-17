// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {JoinInfo} from "@action/interfaces/IGroupActionJoin.sol";
import {ExecutorMode, ISubmitErrors} from "@core/interfaces/ISubmit.sol";

contract MockLOVE20Protocols {
    string public symbol = "TestLOVE20";
    uint256 internal _currentRound = 1;
    uint256 internal _currentJoinRound = 1;
    address public memberNFTAddress;
    address public phaseAddress;
    address public mintAddress;
    address internal submitAddress;
    address internal voteAddress;
    address internal stakeAddress;
    address internal launchAddress;
    bool internal zeroMembership;

    mapping(address => uint256) public balances;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => mapping(uint256 => uint256)) internal _govPower;
    mapping(address => uint256) internal _totalGovPower;
    mapping(address => mapping(uint256 => mapping(uint256 => mapping(uint256 => uint256)))) public actionVotes;
    mapping(address => uint256) public proposalCounts;
    mapping(address => uint8) internal _love20TokenFlags;
    mapping(address => mapping(uint256 => address)) internal _proposalExecutors;
    mapping(address => mapping(uint256 => ExecutorMode)) internal _proposalExecutorModes;
    mapping(address => mapping(uint256 => address)) internal _joinTokenAddresses;
    mapping(address => mapping(uint256 => mapping(uint256 => mapping(uint256 => uint256)))) internal _joinGroupIds;
    mapping(address => mapping(uint256 => mapping(uint256 => mapping(uint256 => uint256)))) internal _ownAmounts;
    mapping(address => mapping(uint256 => mapping(uint256 => mapping(uint256 => uint256)))) internal _providerAmounts;

    constructor() {
        // The mock plays the phase as well, so the round the managers read is the one it reports.
        phaseAddress = address(this);
        mintAddress = address(this);
        submitAddress = address(this);
        voteAddress = address(this);
        stakeAddress = address(this);
        launchAddress = address(this);
    }

    function currentPhase() external view returns (uint256) {
        return _currentRound;
    }

    function setCurrentRound(uint256 round) external {
        _currentRound = round;
    }

    function setCurrentJoinRound(uint256 round) external {
        _currentJoinRound = round;
    }

    function setMemberNFTAddress(address memberNFTAddress_) external {
        memberNFTAddress = memberNFTAddress_;
    }

    function setPhaseAddress(address phaseAddress_) external {
        phaseAddress = phaseAddress_;
    }

    function setMintAddress(address mintAddress_) external {
        mintAddress = mintAddress_;
    }

    function setSubmitAddress(address submitAddress_) external {
        submitAddress = submitAddress_;
    }

    function setVoteAddress(address voteAddress_) external {
        voteAddress = voteAddress_;
    }

    function setStakeAddress(address stakeAddress_) external {
        stakeAddress = stakeAddress_;
    }

    function setLaunchAddress(address launchAddress_) external {
        launchAddress = launchAddress_;
    }

    function setZeroMembership(bool zeroMembership_) external {
        zeroMembership = zeroMembership_;
    }

    function setBalance(address account, uint256 balance) external {
        balances[account] = balance;
    }

    function setGovPower(address token, uint256 memberId, uint256 govPowerAmount) external {
        _totalGovPower[token] = _totalGovPower[token] - _govPower[token][memberId] + govPowerAmount;
        _govPower[token][memberId] = govPowerAmount;
    }

    function setLOVE20Token(address token, bool listed) external {
        _love20TokenFlags[token] = listed ? 1 : 2;
    }

    function setActionsCount(address token, uint256 count) external {
        proposalCounts[token] = count;
    }

    function setProposalExecutor(
        address token,
        uint256 proposalId,
        address executor,
        ExecutorMode mode
    ) external {
        _proposalExecutors[token][proposalId] = executor;
        _proposalExecutorModes[token][proposalId] = mode;
    }

    function setJoinTokenAddress(
        address token,
        uint256 actionId,
        address tokenAddress
    ) external {
        _joinTokenAddresses[token][actionId] = tokenAddress;
    }

    function setParticipation(
        address token,
        uint256 round,
        uint256 actionId,
        uint256 memberId,
        uint256 groupId,
        uint256 ownAmount,
        uint256 providerAmount
    ) external {
        _joinGroupIds[token][actionId][round][memberId] = groupId;
        _ownAmounts[token][actionId][round][memberId] = ownAmount;
        _providerAmounts[token][actionId][round][memberId] = providerAmount;
    }

    function clearParticipation(
        address token,
        uint256 round,
        uint256 actionId,
        uint256 memberId
    ) external {
        delete _joinGroupIds[token][actionId][round][memberId];
        delete _ownAmounts[token][actionId][round][memberId];
        delete _providerAmounts[token][actionId][round][memberId];
    }

    function setActionVotes(
        address token,
        uint256 round,
        uint256 memberId,
        uint256 actionId,
        uint256 votes
    ) external {
        actionVotes[token][round][memberId][actionId] = votes;
    }

    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        require(allowed >= amount, "ALLOWANCE");
        require(balances[from] >= amount, "BALANCE");
        allowance[from][msg.sender] = allowed - amount;
        balances[from] -= amount;
        balances[to] += amount;
        return true;
    }

    function STAKE_ADDRESS() external view returns (address) {
        return stakeAddress;
    }

    function LAUNCH_ADDRESS() external view returns (address) {
        return launchAddress;
    }

    function PHASE_ADDRESS() external view returns (address) {
        return phaseAddress;
    }

    function MEMBER_NFT_ADDRESS() external view returns (address) {
        return memberNFTAddress;
    }

    function MINT_ADDRESS() external view returns (address) {
        return mintAddress;
    }

    function VOTE_ADDRESS() external view returns (address) {
        return voteAddress;
    }

    function SUBMIT_ADDRESS() external view returns (address) {
        return submitAddress;
    }

    function isGroupMember(
        uint256 groupId,
        uint256 memberId
    ) external view returns (bool) {
        return groupId == 0 && memberId == 0 && zeroMembership;
    }

    // The real `Stake` is round-keyed; this double answers only the round the phase reports (zero otherwise).
    function govPower(address tokenAddress, uint256 round, uint256 memberId) external view returns (uint256) {
        if (round != _currentRound) return 0;
        return _govPower[tokenAddress][memberId];
    }

    function totalGovPower(address tokenAddress, uint256 round) external view returns (uint256) {
        if (round != _currentRound) return 0;
        return _totalGovPower[tokenAddress];
    }

    function isLOVE20Token(address tokenAddress) external view returns (bool) {
        uint8 flag = _love20TokenFlags[tokenAddress];
        if (flag == 1) {
            return true;
        }
        if (flag == 2) {
            return false;
        }
        return tokenAddress.code.length != 0;
    }

    function currentRound() external view returns (uint256) {
        return _currentRound;
    }

    function voteAmountByMemberIdByProposalId(
        address tokenAddress,
        uint256 round,
        uint256 memberId,
        uint256 proposalId
    ) external view returns (uint256) {
        return actionVotes[tokenAddress][round][memberId][proposalId];
    }

    function proposalIds(address tokenAddress, uint256, uint256, bool)
        external
        view
        returns (uint256[] memory proposalIdList, uint256 totalCount)
    {
        totalCount = proposalCounts[tokenAddress];
        proposalIdList = new uint256[](0);
    }

    function proposalExecutor(
        address tokenAddress,
        uint256 proposalId
    )
        external
        view
        returns (
            address executor,
            ExecutorMode executorMode
        )
    {
        if (proposalId == 0) {
            revert ISubmitErrors.ProposalNotFound(tokenAddress, proposalId);
        }
        return (_proposalExecutors[tokenAddress][proposalId], _proposalExecutorModes[tokenAddress][proposalId]);
    }

    function joinTokenAddress(
        address tokenAddress,
        uint256 actionId
    ) external view returns (address) {
        return _joinTokenAddresses[tokenAddress][actionId];
    }

    function currentJoinRound() external view returns (uint256) {
        require(_currentJoinRound != 0, "JOIN_NOT_STARTED");
        return _currentJoinRound;
    }

    function joinInfo(
        address tokenAddress,
        uint256 round,
        uint256 actionId,
        uint256 memberId
    )
        external
        view
        returns (JoinInfo memory info)
    {
        info.groupId = _joinGroupIds[tokenAddress][actionId][round][memberId];
        info.ownAmount = _ownAmounts[tokenAddress][actionId][round][memberId];
        info.providerAmount = _providerAmounts[tokenAddress][actionId][round][memberId];
    }

    function isJoined(
        address tokenAddress,
        uint256 actionId,
        uint256 memberId
    ) external view returns (bool joined) {
        if (_currentJoinRound == 0) {
            return false;
        }
        return _ownAmounts[tokenAddress][actionId][_currentJoinRound][memberId]
            + _providerAmounts[tokenAddress][actionId][_currentJoinRound][memberId] != 0;
    }
}
