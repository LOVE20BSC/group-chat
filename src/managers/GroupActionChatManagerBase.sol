// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {TokenManagerBase} from "./TokenManagerBase.sol";
import {IGroupActionChatManager} from "../interfaces/managers/IGroupActionChatManager.sol";
import {IGroupActionExecutor} from "@action/interfaces/IGroupActionExecutor.sol";
import {ExecutorMode, ISubmit} from "@core/interfaces/ISubmit.sol";
import {IVote} from "@core/interfaces/IVote.sol";
import {Pagination} from "@libs/Pagination.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

abstract contract GroupActionChatManagerBase is TokenManagerBase, IGroupActionChatManager {
    address public immutable GROUP_ACTION_EXECUTOR_ADDRESS;
    uint256 public immutable RECENT_ROUNDS;
    address public immutable SUBMIT_ADDRESS;

    struct ManagedAction {
        address tokenAddress;
        uint256 actionId;
    }

    // groupId => managed action
    mapping(uint256 => ManagedAction) internal _managedActionByGroupId;
    // tokenAddress => actionId => groupId; 0 means not managed
    mapping(address => mapping(uint256 => uint256)) internal _groupIdByActionId;
    // tokenAddress => managed actionIds, in activation order
    mapping(address => uint256[]) internal _actionIdsByTokenAddress;

    function actionByGroupId(uint256 groupId)
        external
        view
        returns (
            address tokenAddress,
            uint256 actionId
        )
    {
        ManagedAction storage action = _managedActionByGroupId[groupId];
        return (action.tokenAddress, action.actionId);
    }

    function groupIdByActionId(
        address tokenAddress,
        uint256 actionId
    ) external view returns (uint256 groupId) {
        return _groupIdByActionId[tokenAddress][actionId];
    }

    // forge-lint: disable-next-item(missing-zero-check)
    constructor(
        address groupChatAddress,
        address banSourceAddress,
        address beforePostPluginAddress,
        address afterPostPluginAddress,
        address groupActionExecutorAddress,
        uint256 recentRounds
    ) TokenManagerBase(
        groupChatAddress,
        banSourceAddress,
        beforePostPluginAddress,
        afterPostPluginAddress,
        IGroupActionExecutor(groupActionExecutorAddress).VOTE_ADDRESS()
    ) {
        GROUP_ACTION_EXECUTOR_ADDRESS = groupActionExecutorAddress;
        RECENT_ROUNDS = recentRounds;
        SUBMIT_ADDRESS = IVote(VOTE_ADDRESS).SUBMIT_ADDRESS();
    }

    function activate(
        address tokenAddress,
        uint256 actionId
    ) external returns (uint256 groupId) {
        return _activateManagedAction(tokenAddress, actionId);
    }

    function actions(
        address tokenAddress,
        uint256 offset,
        uint256 limit,
        bool reverse
    )
        external
        view
        returns (
            uint256[] memory actionIds,
            uint256[] memory groupIds,
            uint256 totalCount
        )
    {
        uint256[] storage source = _actionIdsByTokenAddress[tokenAddress];
        totalCount = source.length;
        uint256 count = Pagination.pageCount(totalCount, offset, limit);
        actionIds = new uint256[](count);
        groupIds = new uint256[](count);

        for (uint256 i = 0; i < count; i++) {
            uint256 actionId = source[Pagination.pageIndex(totalCount, offset, i, reverse)];
            actionIds[i] = actionId;
            groupIds[i] = _groupIdByActionId[tokenAddress][actionId];
        }
    }

    function groupIdsByActionIds(
        address tokenAddress,
        uint256[] calldata actionIds
    )
        external
        view
        returns (uint256[] memory groupIds)
    {
        groupIds = new uint256[](actionIds.length);
        for (uint256 i = 0; i < actionIds.length; i++) {
            groupIds[i] = _groupIdByActionId[tokenAddress][actionIds[i]];
        }
    }

    function actionsByGroupIds(uint256[] calldata groupIds)
        external
        view
        returns (
            address[] memory tokenAddresses,
            uint256[] memory actionIds
        )
    {
        tokenAddresses = new address[](groupIds.length);
        actionIds = new uint256[](groupIds.length);
        for (uint256 i = 0; i < groupIds.length; i++) {
            ManagedAction storage action = _managedActionByGroupId[groupIds[i]];
            tokenAddresses[i] = action.tokenAddress;
            actionIds[i] = action.actionId;
        }
    }

    function voteWeight(
        uint256 groupId,
        uint256 voterId
    ) external view returns (uint256) {
        ManagedAction storage action = _managedActionByGroupId[groupId];
        address tokenAddress = action.tokenAddress;
        if (tokenAddress == address(0)) {
            return 0;
        }
        return _currentActionVoteWeight(tokenAddress, action.actionId, voterId);
    }

    function isSenderAllowed(
        uint256 groupId,
        uint256 senderId
    ) external view returns (bool) {
        ManagedAction storage action = _managedActionByGroupId[groupId];
        address tokenAddress = action.tokenAddress;
        return tokenAddress != address(0) && _isActionSenderAllowed(tokenAddress, action.actionId, senderId);
    }

    function _isActionSenderAllowed(
        address tokenAddress,
        uint256 actionId,
        uint256 senderId
    ) internal view virtual returns (bool);

    function _activateManagedAction(
        address tokenAddress,
        uint256 actionId
    ) internal returns (uint256 groupId) {
        _checkLOVE20Token(tokenAddress);
        _checkNotManaged(_groupIdByActionId[tokenAddress][actionId]);
        _checkExistingAction(tokenAddress, actionId);

        string memory symbol = _tokenNamePayload(tokenAddress);
        string memory action = Strings.toString(actionId);
        string memory payload = bytes(symbol).length == 0 ? action : string(abi.encodePacked(symbol, "_", action));
        groupId = _mintManagedGroupForPayload(payload);
        // forge-lint: disable-next-item(missing-events-access-control)
        _managedActionByGroupId[groupId] = ManagedAction({tokenAddress: tokenAddress, actionId: actionId});
        // forge-lint: disable-next-item(missing-events-access-control)
        _groupIdByActionId[tokenAddress][actionId] = groupId;
        _actionIdsByTokenAddress[tokenAddress].push(actionId);
        _activateManagedGroup(groupId);
        emit GroupActionChatActivated({
            tokenAddress: tokenAddress,
            actionId: actionId,
            groupId: groupId,
            operator: msg.sender
        });
    }

    function _managedTokenAddress(uint256 groupId) internal view override returns (address) {
        return _managedActionByGroupId[groupId].tokenAddress;
    }

    function _checkExistingAction(
        address tokenAddress,
        uint256 actionId
    ) internal view {
        if (actionId == 0) {
            revert ActionNotExist(tokenAddress, actionId);
        }

        (, uint256 proposalCount) = ISubmit(SUBMIT_ADDRESS).proposalIds(tokenAddress, 0, 0, false);
        if (actionId > proposalCount) {
            revert ActionNotExist(tokenAddress, actionId);
        }

        (address executor, ExecutorMode executorMode) =
            ISubmit(SUBMIT_ADDRESS).proposalExecutor(tokenAddress, actionId);
        // Core identity and callback mode reject unrelated proposals. The join-token sentinel proves
        // that this exact executor completed the action's business initialization callback.
        if (
            executor != GROUP_ACTION_EXECUTOR_ADDRESS || executorMode != ExecutorMode.Callback
                || IGroupActionExecutor(GROUP_ACTION_EXECUTOR_ADDRESS).joinTokenAddress(tokenAddress, actionId)
                    == address(0)
        ) {
            revert ActionNotExist(tokenAddress, actionId);
        }
    }

    function _hasRecentActionVote(
        address tokenAddress,
        uint256 actionId,
        uint256 memberId
    )
        internal
        view
        returns (bool)
    {
        uint256 round = IVote(VOTE_ADDRESS).currentRound();
        for (uint256 i = 0; i < RECENT_ROUNDS; i++) {
            if (IVote(VOTE_ADDRESS).voteAmountByMemberIdByProposalId(tokenAddress, round, memberId, actionId) != 0) {
                return true;
            }
            if (round <= 1) {
                break;
            }
            unchecked {
                round--;
            }
        }
        return false;
    }

    function _currentActionVoteWeight(
        address tokenAddress,
        uint256 actionId,
        uint256 memberId
    )
        internal
        view
        returns (uint256)
    {
        return IVote(VOTE_ADDRESS).voteAmountByMemberIdByProposalId(
            tokenAddress, IVote(VOTE_ADDRESS).currentRound(), memberId, actionId
        );
    }
}
