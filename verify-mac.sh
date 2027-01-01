#!/bin/bash
# Build for iOS without credentials or an attached phone.
set -euo pipefail
cd "$(dirname "$0")"
plutil -lint Info.plist Apex.xcodeproj/project.pbxproj
python3 check.py
python3 -B voicepacks/test_render.py
mkdir -p DerivedData
xcrun clang -std=c17 -c Race.c -o DerivedData/StrategyRace.o
xcrun swiftc -import-objc-header Race.h PitStrategy.swift PitTests.swift DerivedData/StrategyRace.o -o DerivedData/PitTests
DerivedData/PitTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Strategy.swift SafetyCar.swift SafetyCarTests.swift DerivedData/StrategyRace.o -o DerivedData/SafetyCarTests
DerivedData/SafetyCarTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Strategy.swift SafetyCar.swift RivalWatch.swift RivalTests.swift DerivedData/StrategyRace.o -o DerivedData/RivalTests
DerivedData/RivalTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Strategy.swift SafetyCar.swift RainPlan.swift Board.swift RaceCall.swift RainTests.swift DerivedData/StrategyRace.o -o DerivedData/RainTests
DerivedData/RainTests
xcrun swiftc -import-objc-header Race.h Spotter.swift SpotterTests.swift DerivedData/StrategyRace.o -o DerivedData/SpotterTests
DerivedData/SpotterTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Strategy.swift SafetyCar.swift RacePlan.swift RacePlanTests.swift DerivedData/StrategyRace.o -o DerivedData/RacePlanTests
DerivedData/RacePlanTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Strategy.swift FuelWatch.swift FuelTests.swift DerivedData/StrategyRace.o -o DerivedData/FuelTests
DerivedData/FuelTests
xcrun swiftc -import-objc-header Race.h Debrief.swift DebriefTests.swift DerivedData/StrategyRace.o -o DerivedData/DebriefTests
DerivedData/DebriefTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Strategy.swift Debrief.swift CallScore.swift ScoreTests.swift DerivedData/StrategyRace.o -o DerivedData/ScoreTests
DerivedData/ScoreTests
xcrun swiftc -import-objc-header Race.h Debrief.swift RacePass.swift PassTests.swift DerivedData/StrategyRace.o -o DerivedData/PassTests
DerivedData/PassTests
xcrun swiftc -import-objc-header Race.h Stint.swift StintTests.swift DerivedData/StrategyRace.o -o DerivedData/StintTests
DerivedData/StintTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift ConversationTests.swift DerivedData/StrategyRace.o -o DerivedData/ConversationTests
DerivedData/ConversationTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift Strategist.swift StrategyTests.swift DerivedData/StrategyRace.o -o DerivedData/StrategyTests
DerivedData/StrategyTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift Questions.swift Commands.swift TalkButton.swift CommandTests.swift DerivedData/StrategyRace.o -o DerivedData/CommandTests
DerivedData/CommandTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift Questions.swift Commands.swift TalkButton.swift TalkTests.swift DerivedData/StrategyRace.o -o DerivedData/TalkTests
DerivedData/TalkTests
xcrun swiftc -D DEBUG -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift Questions.swift Commands.swift TalkButton.swift RaceAnswers.swift RadioLog.swift QuestionTests.swift DerivedData/StrategyRace.o -o DerivedData/QuestionTests
DerivedData/QuestionTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift Questions.swift Commands.swift TalkButton.swift Debrief.swift CallScore.swift RehearsalTests.swift DerivedData/StrategyRace.o -o DerivedData/RehearsalTests
DerivedData/RehearsalTests
xcrun swiftc -D DEBUG -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift SafetyCar.swift Board.swift RaceCall.swift Debrief.swift Setup.swift PlayerSettings.swift Account.swift TestAccounts.swift CallTests.swift DerivedData/StrategyRace.o -o DerivedData/CallTests
DerivedData/CallTests
xcrun swiftc -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift Questions.swift Commands.swift TalkButton.swift Board.swift RaceCall.swift LapCoach.swift TrialDemo.swift CoachTests.swift DerivedData/StrategyRace.o -o DerivedData/CoachTests
DerivedData/CoachTests
xcrun swiftc NaturalVoice.swift Voice.swift VoiceTests.swift -o DerivedData/VoiceTests
DerivedData/VoiceTests
xcodebuild -project Apex.xcodeproj -scheme Apex -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/DerivedData" \
  CODE_SIGNING_ALLOWED=NO build
