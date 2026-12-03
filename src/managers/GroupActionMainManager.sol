// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {IGroupActionExecutor} from "@action/interfaces/IGroupActionExecutor.sol";
import {JoinInfo} from "@action/interfaces/IGroupActionJoin.sol";
import {GroupActionChatManagerBase} from "./GroupActionChatManagerBase.sol";

contract GroupActionMainManager is GroupActionChatManagerBase {
    constructor(
        address groupChatAddress,
        address banSourceAddress,
        address beforePostPluginAddress,
        address afterPostPluginAddress,
        address voteAddress,
        address groupActionExecutorAddress,
        uint256 recentRounds
    )
        GroupActionChatManagerBase(
            groupChatAddress,
            banSourceAddress,
            beforePostPluginAddress,
            afterPostPluginAddress,
            voteAddress,
            groupActionExecutorAddress,
            recentRounds
        )
    {}

    function _typeCode() internal pure override returns (string memory) {
        return "am";
    }

    function _isActionSenderAllowed(
        address tokenAddress,
        uint256 actionId,
        uint256 senderId
    ) internal view override returns (bool) {
        return _hasRecentActionVote(tokenAddress, actionId, senderId)
            || _hasCurrentActionParticipation(tokenAddress, actionId, senderId);
    }

    function _hasCurrentActionParticipation(
        address tokenAddress,
        uint256 actionId,
        uint256 memberId
    ) internal view returns (bool) {
        if (currentPhase() < 2) {
            return false;
        }
        uint256 round = IGroupActionExecutor(GROUP_ACTION_EXECUTOR_ADDRESS).currentJoinRound();
        JoinInfo memory info =
            IGroupActionExecutor(GROUP_ACTION_EXECUTOR_ADDRESS).joinInfo(tokenAddress, round, actionId, memberId);
        return info.groupId != 0 || info.ownAmount != 0 || info.providerAmount != 0;
    }
}
