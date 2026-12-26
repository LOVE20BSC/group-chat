// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {GroupActionExecutor} from "@action/GroupActionExecutor.sol";
import {GroupActionExecutorTestBase} from "../lib/action/test/GroupActionExecutorTestBase.sol";
import {GroupAdmin} from "../src/GroupAdmin.sol";
import {GroupChat} from "../src/GroupChat.sol";
import {GroupMember} from "../src/GroupMember.sol";
import {IGroupChat} from "../src/interfaces/IGroupChat.sol";
import {GroupJoinScopeSource} from "../src/sources/scope/GroupJoinScopeSource.sol";

contract SharedGroupJoinScopeTest is GroupActionExecutorTestBase {
    function testPostingTracksParticipationThroughAnotherExecutor() external {
        _openJoinPhase();
        GroupActionExecutor reader = new GroupActionExecutor(address(mint), address(groupJoin));
        GroupAdmin admin = new GroupAdmin(address(memberNFT), 20);
        GroupMember members = new GroupMember(address(admin));
        GroupJoinScopeSource scope = new GroupJoinScopeSource(address(members), address(reader));
        GroupChat chat = new GroupChat(address(admin), address(phase));
        vm.prank(GROUP_OWNER);
        chat.activateChat(GROUP_ID, address(scope), address(0), address(0), address(0));

        _assertScopeRejected(chat);
        _fundJoinTokenFor(MEMBER1, 1e18);
        _join(MEMBER1_ID, 1e18, 0);
        require(executor.isJoined(address(token), ACTION_ID, MEMBER1_ID), "action participation missing");
        require(!reader.isJoined(address(token), ACTION_ID, MEMBER1_ID), "action belongs to another executor");
        vm.prank(MEMBER1);
        chat.post(GROUP_ID, MEMBER1_ID, "joined", new uint256[](0), false, 0);

        _exit(MEMBER1_ID);
        require(groupMemberRelation.hasRelation(GROUP_ID, MEMBER1_ID), "permanent relation missing");
        _assertScopeRejected(chat);
    }

    function _assertScopeRejected(GroupChat chat) private view {
        (bool allowed, IGroupChat.PostRejectionReason reason) = chat.canPost(GROUP_ID, MEMBER1_ID);
        require(!allowed && reason == IGroupChat.PostRejectionReason.ScopeRejected, "expected scope rejection");
    }
}
