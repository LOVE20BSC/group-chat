// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {GroupChat} from "../src/GroupChat.sol";
import {IGroupChat, IGroupChatErrors} from "../src/interfaces/IGroupChat.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {MockPhase} from "./mocks/MockPhase.sol";
import {GroupChatFixture} from "./utils/GroupChatFixture.sol";
import {Vm} from "./utils/TestBase.sol";

contract GroupChatMessagesTest is GroupChatFixture {
    function testT040_post_ownerCanPostWithOwnedSenderId() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "hello");

        assertEq(messagesTotal(chat, groupId), 1);

        IGroupChat.Message[] memory result = messagesOf(chat, groupId, 0, 1, false);
        assertEq(result.length, 1);
        assertEq(result[0].groupId, groupId);
        assertEq(result[0].senderId, senderId);
        assertEq(result[0].senderAddress, senderOwner);
        assertEq(result[0].phase, 1);
        assertEq(result[0].messageId, 1);
        assertEq(result[0].content, "hello");
        assertEq(result[0].blockNumber, originBlocks);
        assertEq(result[0].timestamp, block.timestamp);
        assertEq(result[0].mentionedSenderIds.length, 0);
        assertTrue(!result[0].mentionAll);
        assertEq(result[0].quotedMessageId, 0);
    }

    // T041 is intentionally unused: its cross-group-no-plugin case duplicates testT070 in
    // GroupChatPlugins.t.sol, and its extra assertion was constant-true. IDs are stable labels.
    function testT042_post_revertsForNonSenderOwner() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(other);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.NotMemberOwner.selector, senderId));
        _post(groupId, senderId, "hello");
    }

    function testT042B_post_rejectsMissingSenderId() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, uint256(999_999))
        );
        _post(groupId, 999_999, "missing sender");
    }

    function testT043T044T045T046T047_postInvalidCases() public {
        vm.prank(chatOwner);
        chat.activateChat(groupId, address(0), address(0), address(0), address(0));

        vm.roll(originBlocks);
        vm.prank(thirdMemberOwner);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.NotMemberOwner.selector, senderId));
        _post(groupId, senderId, "foreign-send");

        vm.prank(chatOwner);
        chat.setPostingAllowed(groupId, groupId, false);

        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.PostingNotAllowed.selector, groupId));
        _post(groupId, senderId, "stopped");

        vm.prank(chatOwner);
        chat.setPostingAllowed(groupId, groupId, true);

        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.ContentEmpty.selector));
        _post(groupId, senderId, "");

        uint256 maxContentLength = chat.MAX_CONTENT_LENGTH();
        bytes memory tooLongBytes = new bytes(maxContentLength + 1);
        string memory tooLong = string(tooLongBytes);
        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(IGroupChatErrors.ContentTooLong.selector, maxContentLength + 1, maxContentLength)
        );
        _post(groupId, senderId, tooLong);

        MockPhase futurePhase = new MockPhase(block.number + 1000, phaseBlocks);
        GroupChat futureChat = new GroupChat(address(baseGroupAdmin), address(futurePhase));
        vm.prank(chatOwner);
        futureChat.activateChat(groupId, address(0), address(0), address(0), address(0));

        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.PhaseNotStarted.selector, 1, 0));
        futureChat.post(groupId, senderId, "early", _emptyMentionedSenderIds(), false, 0);
    }

    function testT048_postStoresMentionedSenderIdsAndMentionMessageIds() public {
        _activateEmpty();

        uint256 thirdMentionedSenderId = groupNft.mint(other);
        uint256 fourthMentionedSenderId = groupNft.mint(other);
        uint256[] memory mentionedSenderIds = new uint256[](4);
        mentionedSenderIds[0] = otherGroupId;
        mentionedSenderIds[1] = thirdMemberId;
        mentionedSenderIds[2] = thirdMentionedSenderId;
        mentionedSenderIds[3] = fourthMentionedSenderId;

        vm.roll(originBlocks);
        // Two priming posts keep `messageId` (3) apart from `groupId` (1), `senderId` (2) and the mention count (4).
        vm.prank(senderOwner);
        _post(groupId, senderId, "prime one");
        vm.prank(senderOwner);
        _post(groupId, senderId, "prime two");
        vm.recordLogs();
        vm.prank(senderOwner);
        _postWithMentionedSenderIds(groupId, senderId, "hello @two", mentionedSenderIds, false);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertEq(logs.length, 5);
        assertEq(logs[0].emitter, address(chat));
        assertEq(logs[0].topics[0], MESSAGE_POSTED_SIG);
        assertEq(logs[0].topics[1], bytes32(groupId));
        assertEq(logs[0].topics[2], bytes32(uint256(3)));
        assertEq(logs[0].topics[3], bytes32(senderId));
        (
            address postedSender,
            uint256 postedPhase,
            uint256 postedQuotedMessageId,
            bool postedHasQuote,
            bool postedMentionAll,
            uint256 postedMentionedSenderCount,
            string memory postedContent
        ) = _decodeMessagePostedData(logs[0].data);
        assertEq(postedSender, senderOwner);
        assertEq(postedPhase, 1);
        assertEq(postedContent, "hello @two");
        assertEq(postedQuotedMessageId, 0);
        assertTrue(!postedHasQuote);
        assertTrue(!postedMentionAll);
        assertEq(postedMentionedSenderCount, 4);
        assertEq(postedMentionedSenderCount, logs.length - 1);
        for (uint256 i = 0; i < mentionedSenderIds.length; i++) {
            assertEq(logs[i + 1].emitter, address(chat));
            assertEq(logs[i + 1].topics[0], SENDER_MENTIONED_SIG);
            assertEq(logs[i + 1].topics[1], bytes32(groupId));
            assertEq(uint256(logs[i + 1].topics[2]), 3);
            assertEq(uint256(logs[i + 1].topics[3]), mentionedSenderIds[i]);
        }

        IGroupChat.Message[] memory result = messagesOf(chat, groupId, 2, 1, false);
        assertEq(result.length, 1);
        assertEq(result[0].mentionedSenderIds.length, 4);
        assertEq(result[0].mentionedSenderIds[0], otherGroupId);
        assertEq(result[0].mentionedSenderIds[1], thirdMemberId);
        assertEq(result[0].mentionedSenderIds[2], thirdMentionedSenderId);
        assertEq(result[0].mentionedSenderIds[3], fourthMentionedSenderId);
        assertTrue(!result[0].mentionAll);
        assertEq(result[0].quotedMessageId, 0);

        assertEq(mentionedMessagesTotal(chat, groupId, otherGroupId), 1);
        assertEq(mentionedMessagesTotal(chat, groupId, thirdMemberId), 1);
        assertEq(mentionedMessagesTotal(chat, groupId, 999999), 0);

        IGroupChat.Message[] memory byMention = messagesByMentionedSenderIdOf(chat, groupId, thirdMemberId, 0, 10, false);
        assertEq(byMention.length, 1);
        assertEq(byMention[0].messageId, 3);
        assertEq(byMention[0].mentionedSenderIds.length, 4);

        uint256[] memory messageIds = messageIdsByMentionedSenderIdOf(chat, groupId, otherGroupId, 0, 10, false);
        assertEq(messageIds.length, 1);
        assertEq(messageIds[0], 3);
        assertEq(messagesByMentionedSenderIdOf(chat, groupId, 999999, 0, 10, false).length, 0);
        assertEq(messageIdsByMentionedSenderIdOf(chat, groupId, 999999, 0, 10, false).length, 0);

        uint256[] memory futureMentionedSenderIds = new uint256[](1);
        futureMentionedSenderIds[0] = 999999;
        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, uint256(999_999))
        );
        _postWithMentionedSenderIds(groupId, senderId, "future mention", futureMentionedSenderIds, false);
    }

    function testT049_postRejectsDuplicateMentionedSenderIdsAndRestrictsMentionAll() public {
        vm.prank(chatOwner);
        chat.activateChat(groupId, address(0), address(0), address(0), address(0));

        uint256[] memory duplicateMentionedSenderIds = new uint256[](2);
        duplicateMentionedSenderIds[0] = otherGroupId;
        duplicateMentionedSenderIds[1] = otherGroupId;

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.DuplicateMemberId.selector, otherGroupId));
        _postWithMentionedSenderIds(groupId, senderId, "dup", duplicateMentionedSenderIds, false);

        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.MentionAllUnauthorized.selector, groupId, senderId));
        _postWithMentionedSenderIds(groupId, senderId, "@all-sender", _emptyMentionedSenderIds(), true);

        vm.prank(chatOwner);
        vm.recordLogs();
        _postWithMentionedSenderIds(groupId, groupId, "@all-owner", _emptyMentionedSenderIds(), true);
        Vm.Log[] memory mentionAllLogs = vm.getRecordedLogs();

        assertEq(mentionAllLogs.length, 1);
        assertEq(mentionAllLogs[0].emitter, address(chat));
        assertEq(mentionAllLogs[0].topics[0], MESSAGE_POSTED_SIG);
        assertEq(mentionAllLogs[0].topics[1], bytes32(groupId));
        assertEq(mentionAllLogs[0].topics[2], bytes32(uint256(1)));
        (, , , , bool mentionAllFlag, uint256 emittedMentionedSenderCount, ) =
            _decodeMessagePostedData(mentionAllLogs[0].data);
        assertTrue(mentionAllFlag);
        assertEq(emittedMentionedSenderCount, 0);

        vm.prank(other);
        _post(groupId, otherGroupId, "plain");

        uint256 adminId = groupNft.mint(senderOwner);
        uint256[] memory adminIds = new uint256[](1);
        adminIds[0] = adminId;
        vm.prank(chatOwner);
        baseGroupAdmin.addAdmins(groupId, groupId, adminIds);
        vm.prank(senderOwner);
        _postWithMentionedSenderIds(groupId, adminId, "@all-admin", _emptyMentionedSenderIds(), true);

        IGroupChat.Message[] memory result = messagesOf(chat, groupId, 0, 10, false);
        assertEq(result.length, 3);
        assertTrue(result[0].mentionAll);
        assertTrue(!result[1].mentionAll);
        assertTrue(result[2].mentionAll);

        assertEq(mentionAllMessagesTotal(chat, groupId), 2);

        IGroupChat.Message[] memory byMentionAll = mentionAllMessagesOf(chat, groupId, 0, 10, false);
        assertEq(byMentionAll.length, 2);
        assertEq(byMentionAll[0].messageId, 1);
        assertEq(byMentionAll[1].messageId, 3);

        IGroupChat.Message[] memory byMentionAllReverse = mentionAllMessagesOf(chat, groupId, 0, 1, true);
        assertEq(byMentionAllReverse.length, 1);
        assertEq(byMentionAllReverse[0].messageId, 3);

        uint256[] memory messageIds = mentionAllMessageIdsOf(chat, groupId, 0, 10, false);
        assertEq(messageIds.length, 2);
        assertEq(messageIds[0], 1);
        assertEq(messageIds[1], 3);

        uint256[] memory reverseMessageIds = mentionAllMessageIdsOf(chat, groupId, 1, 1, true);
        assertEq(reverseMessageIds.length, 1);
        assertEq(reverseMessageIds[0], 1);
    }

    function testT049B_mentionAllSurvivesAdminNftTransfer() public {
        vm.prank(chatOwner);
        chat.activateChat(groupId, address(0), address(0), address(0), address(0));

        uint256 adminId = groupNft.mint(senderOwner);
        uint256[] memory adminIds = new uint256[](1);
        adminIds[0] = adminId;
        vm.prank(chatOwner);
        baseGroupAdmin.addAdmins(groupId, groupId, adminIds);
        groupNft.transferFrom(senderOwner, other, adminId);

        vm.roll(originBlocks);
        vm.prank(other);
        _postWithMentionedSenderIds(groupId, adminId, "@all-admin", _emptyMentionedSenderIds(), true);
        assertTrue(chat.message(groupId, 1).mentionAll);

        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.NotMemberOwner.selector, adminId));
        _postWithMentionedSenderIds(groupId, adminId, "@all-old-owner", _emptyMentionedSenderIds(), true);
    }

    function testT050_phaseInfoAcrossPhases() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "r0-0");
        vm.prank(other);
        _post(groupId, otherGroupId, "r0-1");

        vm.roll(originBlocks + phaseBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "r1-0");

        assertEq(phasesTotal(chat, groupId), 2);

        IGroupChat.PhaseSpan memory phase0 = chat.phaseInfo(groupId, 1);
        assertEq(phase0.phase, 1);
        assertEq(phase0.startMessageId, 1);
        assertEq(phase0.endMessageId, 2);
        assertEq(phase0.messageCount, 2);

        IGroupChat.PhaseSpan memory phase1 = chat.phaseInfo(groupId, 2);
        assertEq(phase1.phase, 2);
        assertEq(phase1.startMessageId, 3);
        assertEq(phase1.endMessageId, 3);
        assertEq(phase1.messageCount, 1);

        uint256[] memory phases = new uint256[](3);
        phases[0] = 2;
        phases[1] = 99;
        phases[2] = 1;

        IGroupChat.PhaseSpan[] memory batch = chat.phaseInfosByPhases(groupId, phases);
        assertEq(batch.length, 3);
        assertEq(batch[0].phase, 2);
        assertEq(batch[0].startMessageId, 3);
        assertEq(batch[0].endMessageId, 3);
        assertEq(batch[0].messageCount, 1);
        assertEq(batch[1].phase, 99);
        assertEq(batch[1].startMessageId, 0);
        assertEq(batch[1].endMessageId, 0);
        assertEq(batch[1].messageCount, 0);
        assertEq(batch[2].phase, 1);
        assertEq(batch[2].startMessageId, 1);
        assertEq(batch[2].endMessageId, 2);
        assertEq(batch[2].messageCount, 2);
    }

    function testT050B_messagePhaseIsFrozenWhenPhaseIsRecalibrated() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "phase-1");

        vm.roll(originBlocks + phaseBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "phase-2");
        assertEq(chat.currentPhase(), 2);

        phase.setPhase(originBlocks, phaseBlocks / 2);
        assertEq(chat.currentPhase(), 3);

        IGroupChat.Message memory second = chat.message(groupId, 2);
        assertEq(second.phase, 2);
        assertEq(messagesByPhaseTotal(chat, groupId, 2), 1);
        assertEq(messagesByPhaseTotal(chat, groupId, 3), 0);
        assertEq(messagesByPhaseOf(chat, groupId, 2, 0, 10, false)[0].messageId, 2);

        vm.prank(senderOwner);
        _post(groupId, senderId, "phase-3");

        assertEq(chat.message(groupId, 3).phase, 3);
        assertEq(chat.phaseInfo(groupId, 2).messageCount, 1);
        assertEq(chat.phaseInfo(groupId, 3).messageCount, 1);
        assertEq(phasesTotal(chat, groupId), 3);
    }

    function testT051T052T053T054T055_phaseAndPaginationBoundaries() public {
        _activateEmpty();

        assertEq(messagesByPhaseTotal(chat, groupId, 99), 0);
        IGroupChat.PhaseSpan memory emptyPhase = chat.phaseInfo(groupId, 99);
        assertEq(emptyPhase.phase, 99);
        assertEq(emptyPhase.startMessageId, 0);
        assertEq(emptyPhase.endMessageId, 0);
        assertEq(emptyPhase.messageCount, 0);

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "m0");
        vm.prank(other);
        _post(groupId, otherGroupId, "m1");
        vm.prank(senderOwner);
        _post(groupId, senderId, "m2");

        vm.roll(originBlocks + phaseBlocks);
        vm.prank(other);
        _post(groupId, otherGroupId, "m3");

        vm.roll(originBlocks + phaseBlocks * 2);
        vm.prank(senderOwner);
        _post(groupId, senderId, "m4");

        IGroupChat.Message[] memory messagesForward = messagesOf(chat, groupId, 1, 2, false);
        assertEq(messagesForward.length, 2);
        assertEq(messagesForward[0].messageId, 2);
        assertEq(messagesForward[1].messageId, 3);

        IGroupChat.Message[] memory messagesReverse = messagesOf(chat, groupId, 1, 2, true);
        assertEq(messagesReverse.length, 2);
        assertEq(messagesReverse[0].messageId, 4);
        assertEq(messagesReverse[1].messageId, 3);

        IGroupChat.Message[] memory phase0Reverse = messagesByPhaseOf(chat, groupId, 1, 1, 2, true);
        assertEq(phase0Reverse.length, 2);
        assertEq(phase0Reverse[0].messageId, 2);
        assertEq(phase0Reverse[1].messageId, 1);

        IGroupChat.PhaseSpan[] memory phasesForward = phasesOf(chat, groupId, 1, 2, false);
        assertEq(phasesForward.length, 2);
        assertEq(phasesForward[0].phase, 2);
        assertEq(phasesForward[1].phase, 3);

        IGroupChat.PhaseSpan[] memory phasesReverse = phasesOf(chat, groupId, 1, 2, true);
        assertEq(phasesReverse.length, 2);
        assertEq(phasesReverse[0].phase, 2);
        assertEq(phasesReverse[1].phase, 1);

        (IGroupChat.Message[] memory outOfRange, uint256 outOfRangeTotal) = chat.messages(groupId, 99, 10, false);
        assertEq(outOfRange.length, 0);
        assertEq(outOfRangeTotal, 5);

        (IGroupChat.Message[] memory phaseOutOfRange, uint256 phaseOutOfRangeTotal) =
            chat.messagesByPhase(groupId, 1, 99, 10, false);
        assertEq(phaseOutOfRange.length, 0);
        assertEq(phaseOutOfRangeTotal, 3);

        (IGroupChat.PhaseSpan[] memory phasesOutOfRange, uint256 phasesOutOfRangeTotal) =
            chat.phases(groupId, 99, 10, false);
        assertEq(phasesOutOfRange.length, 0);
        assertEq(phasesOutOfRangeTotal, 3);

        (IGroupChat.Message[] memory messagesCountOnly, uint256 messagesCountOnlyTotal) =
            chat.messages(groupId, 0, 0, false);
        assertEq(messagesCountOnly.length, 0);
        assertEq(messagesCountOnlyTotal, 5);

        (IGroupChat.Message[] memory phaseCountOnly, uint256 phaseCountOnlyTotal) =
            chat.messagesByPhase(groupId, 1, 0, 0, false);
        assertEq(phaseCountOnly.length, 0);
        assertEq(phaseCountOnlyTotal, 3);

        (IGroupChat.PhaseSpan[] memory phasesCountOnly, uint256 phasesCountOnlyTotal) =
            chat.phases(groupId, 0, 0, false);
        assertEq(phasesCountOnly.length, 0);
        assertEq(phasesCountOnlyTotal, 3);
    }

    function testT060AndT062_messagesBySenderAndMessageIdsStayAligned() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "s-0");
        vm.prank(other);
        _post(groupId, otherGroupId, "o-1");
        vm.prank(senderOwner);
        _post(groupId, senderId, "s-2");

        assertEq(messagesBySenderIdTotal(chat, groupId, senderId), 2);

        IGroupChat.Message[] memory senderMessages = messagesBySenderIdOf(chat, groupId, senderId, 0, 10, false);
        assertEq(senderMessages.length, 2);
        assertEq(senderMessages[0].messageId, 1);
        assertEq(senderMessages[1].messageId, 3);

        uint256[] memory messageIds = messageIdsBySenderIdOf(chat, groupId, senderId, 0, 10, false);
        assertEq(messageIds.length, 2);
        assertEq(messageIds[0], 1);
        assertEq(messageIds[1], 3);

        uint256[] memory reverseMessageIds = messageIdsBySenderIdOf(chat, groupId, senderId, 0, 10, true);
        assertEq(reverseMessageIds.length, 2);
        assertEq(reverseMessageIds[0], 3);
        assertEq(reverseMessageIds[1], 1);
    }

    function testT061T064_senderCountMatchesAndNonexistentSenderDoesNotRevert() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "m0");
        vm.prank(senderOwner);
        _post(groupId, senderId, "m1");

        assertEq(messagesBySenderIdTotal(chat, groupId, senderId), 2);
        assertEq(messagesBySenderIdOf(chat, groupId, senderId, 0, 10, false).length, 2);
        assertEq(messageIdsBySenderIdOf(chat, groupId, senderId, 0, 10, false).length, 2);

        assertEq(messagesBySenderIdTotal(chat, groupId, 999999), 0);
        assertEq(messagesBySenderIdOf(chat, groupId, 999999, 0, 10, false).length, 0);
        assertEq(messageIdsBySenderIdOf(chat, groupId, 999999, 0, 10, false).length, 0);
    }

    function testT063T068_senderEmptyViewsAndPaginationBoundaries() public {
        _activateEmpty();

        assertEq(messagesBySenderIdTotal(chat, groupId, 999), 0);
        assertEq(messagesBySenderIdOf(chat, groupId, 999, 0, 10, false).length, 0);
        assertEq(messageIdsBySenderIdOf(chat, groupId, 999, 0, 10, false).length, 0);
        assertEq(senderIdsTotal(chat, groupId), 0);
        assertEq(senderIdsOf(chat, groupId, 0, 0, false).length, 0);
        assertEq(senderIdsOf(chat, groupId, 99, 10, false).length, 0);
    }

    function testT065AndT066AndT067_senderIdsKeepFirstAppearanceOrder() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "s-0");
        vm.prank(other);
        _post(groupId, otherGroupId, "o-1");
        vm.prank(senderOwner);
        _post(groupId, senderId, "s-2");

        assertEq(senderIdsTotal(chat, groupId), 2);

        uint256[] memory senders = senderIdsOf(chat, groupId, 0, 10, false);
        assertEq(senders.length, 2);
        assertEq(senders[0], senderId);
        assertEq(senders[1], otherGroupId);

        uint256[] memory reverseSenders = senderIdsOf(chat, groupId, 0, 10, true);
        assertEq(reverseSenders.length, 2);
        assertEq(reverseSenders[0], otherGroupId);
        assertEq(reverseSenders[1], senderId);
    }

    function testT083_messagePostedCarriesBodyQuoteAndMentionFlags() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.recordLogs();
        vm.prank(senderOwner);
        _post(groupId, senderId, "signal");
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertEq(logs.length, 1);
        assertEq(logs[0].emitter, address(chat));
        assertEq(logs[0].topics[0], MESSAGE_POSTED_SIG);
        assertEq(logs[0].topics[1], bytes32(groupId));
        assertEq(logs[0].topics[2], bytes32(uint256(1)));
        assertEq(logs[0].topics[3], bytes32(senderId));
        (
            address sender,
            uint256 phase,
            uint256 quotedMessageId,
            bool hasQuote,
            bool mentionAll,
            uint256 mentionedSenderCount,
            string memory content
        ) = _decodeMessagePostedData(logs[0].data);
        assertEq(sender, senderOwner);
        assertEq(phase, 1);
        assertEq(content, "signal");
        assertEq(quotedMessageId, 0);
        assertTrue(!hasQuote);
        assertTrue(!mentionAll);
        assertEq(mentionedSenderCount, 0);

        vm.recordLogs();
        vm.prank(senderOwner);
        _postWithQuote(groupId, senderId, "quoted", 1);
        logs = vm.getRecordedLogs();

        (,, quotedMessageId, hasQuote, mentionAll, mentionedSenderCount, content) =
            _decodeMessagePostedData(logs[0].data);
        assertEq(logs[0].topics[1], bytes32(groupId));
        assertEq(logs[0].topics[2], bytes32(uint256(2)));
        assertEq(content, "quoted");
        assertEq(quotedMessageId, 1);
        assertTrue(hasQuote);
        assertTrue(!mentionAll);
        assertEq(mentionedSenderCount, 0);
    }

    function testT084_messageViewReadsSingleMessageAndRevertsWhenMissing() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "single");

        IGroupChat.Message memory fetched = chat.message(groupId, 1);
        assertEq(fetched.groupId, groupId);
        assertEq(fetched.senderId, senderId);
        assertEq(fetched.content, "single");
        assertEq(fetched.messageId, 1);
        assertEq(fetched.quotedMessageId, 0);

        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.MessageNotFound.selector, groupId, uint256(0)));
        chat.message(groupId, 0);

        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.MessageNotFound.selector, groupId, uint256(2)));
        chat.message(groupId, 2);
    }

    function testT085_postStoresQuotedMessageIdAndRejectsInvalidQuote() public {
        _activateEmpty();

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        _post(groupId, senderId, "m0");

        vm.prank(senderOwner);
        _post(groupId, senderId, "m1");

        vm.prank(other);
        _postWithQuote(groupId, otherGroupId, "quote-m0", 1);

        IGroupChat.Message memory fetched = chat.message(groupId, 3);
        assertEq(fetched.messageId, 3);
        assertEq(fetched.quotedMessageId, 1);

        vm.prank(other);
        vm.expectRevert(abi.encodeWithSelector(IGroupChatErrors.QuotedMessageNotFound.selector, groupId, uint256(4)));
        _postWithQuote(groupId, otherGroupId, "future", 4);
    }

    function testT086_postRejectsTooManyMentionedSenderIds() public {
        _activateEmpty();

        uint256 maxMentionedSenderIds = chat.MAX_MENTIONED_SENDER_IDS();
        // Distinct ids keep the length check ahead of the duplicate check from masking each other.
        uint256[] memory mentionedSenderIds = _distinctSenderIds(maxMentionedSenderIds + 1);

        vm.roll(originBlocks);
        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(
                IGroupChatErrors.TooManyMentionedSenderIds.selector, maxMentionedSenderIds + 1, maxMentionedSenderIds
            )
        );
        _postWithMentionedSenderIds(groupId, senderId, "too-many", mentionedSenderIds, false);
    }

    function testT086B_postAcceptsExactContentAndMentionLimits() public {
        _activateEmpty();

        uint256 maxContentLength = chat.MAX_CONTENT_LENGTH();
        bytes memory maxContentBytes = new bytes(maxContentLength);
        for (uint256 i = 0; i < maxContentLength; i++) {
            maxContentBytes[i] = bytes1("a");
        }
        string memory maxContent = string(maxContentBytes);
        uint256[] memory mentionedSenderIds = _distinctSenderIds(chat.MAX_MENTIONED_SENDER_IDS());

        vm.roll(originBlocks);
        vm.recordLogs();
        vm.prank(senderOwner);
        _postWithMentionedSenderIds(groupId, senderId, maxContent, mentionedSenderIds, false);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertEq(logs.length, 1 + mentionedSenderIds.length);
        assertEq(logs[0].emitter, address(chat));
        assertEq(logs[0].topics[0], MESSAGE_POSTED_SIG);
        (, , , bool hasQuote, bool mentionAll, uint256 mentionedSenderCount, string memory content) =
            _decodeMessagePostedData(logs[0].data);
        assertEq(content, maxContent);
        assertTrue(!hasQuote);
        assertTrue(!mentionAll);
        assertEq(mentionedSenderCount, mentionedSenderIds.length);
        assertEq(mentionedSenderCount, logs.length - 1);
        for (uint256 i = 0; i < mentionedSenderIds.length; i++) {
            assertEq(logs[i + 1].topics[0], SENDER_MENTIONED_SIG);
            assertEq(uint256(logs[i + 1].topics[2]), 1);
            assertEq(uint256(logs[i + 1].topics[3]), mentionedSenderIds[i]);
        }

        IGroupChat.Message memory stored = chat.message(groupId, 1);
        assertEq(stored.content, maxContent);
        assertEq(stored.mentionedSenderIds.length, mentionedSenderIds.length);
    }

    function _distinctSenderIds(uint256 count) internal returns (uint256[] memory senderIds) {
        senderIds = new uint256[](count);
        uint256 cursor;
        senderIds[cursor++] = groupId;
        senderIds[cursor++] = senderId;
        senderIds[cursor++] = otherGroupId;
        senderIds[cursor++] = thirdMemberId;
        while (cursor < count) {
            senderIds[cursor++] = groupNft.mint(other);
        }
    }
}
