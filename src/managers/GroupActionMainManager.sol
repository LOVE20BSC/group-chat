// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {IGroupActionExecutor} from "@action/interfaces/IGroupActionExecutor.sol";
import {GroupActionChatManagerBase} from "./GroupActionChatManagerBase.sol";

contract GroupActionMainManager is GroupActionChatManagerBase {
    constructor(
        address groupChatAddress,
        address banSourceAddress,
        address beforePostPluginAddress,
        address afterPostPluginAddress,
        uint256 recentRounds
    )
        GroupActionChatManagerBase(
            groupChatAddress,
            banSourceAddress,
            beforePostPluginAddress,
            afterPostPluginAddress,
            recentRounds
        )
    {}

    function _typeCode() internal pure override returns (string memory) {
        return "am";
    }

    function _isActionSenderAllowed(
        ManagedAction storage action,
        uint256 senderId
    ) internal view override returns (bool) {
        return _hasRecentActionVote(action.tokenAddress, action.actionId, senderId)
            || IGroupActionExecutor(action.executorAddress).isJoined(
                action.tokenAddress, action.actionId, senderId
            );
    }
}
