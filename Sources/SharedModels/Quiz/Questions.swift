//
//  Questions.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 13.07.26.
//

import Foundation

public extension DTO.QuizQuestionWithoutSolution {
    func asQuestionWithSolution() -> DTO.QuizQuestionWithSolution? {
        switch self {
        case .dragAndDrop(let dnd):
            return .dragAndDrop(.init(id: dnd.id,
                                      title: dnd.title,
                                      text: dnd.text,
                                      hint: dnd.hint,
                                      points: dnd.points,
                                      scoringType: dnd.scoringType,
                                      randomizeOrder: dnd.randomizeOrder,
                                      invalid: dnd.invalid,
                                      _type: .dragAndDrop,
                                      explanation: nil,
                                      backgroundFilePath: dnd.backgroundFilePath,
                                      dropLocations: dnd.dropLocations,
                                      dragItems: dnd.dragItems,
                                      correctMappings: nil))
        case .shortAnswer(let sa):
            return .shortAnswer(.init(id: sa.id,
                                      title: sa.title,
                                      text: sa.text,
                                      hint: sa.hint,
                                      points: sa.points,
                                      scoringType: sa.scoringType,
                                      randomizeOrder: sa.randomizeOrder,
                                      invalid: sa.invalid,
                                      _type: .shortAnswer,
                                      explanation: nil,
                                      spots: sa.spots,
                                      solutions: sa.solutions,
                                      similarityValue: sa.similarityValue,
                                      matchLetterCase: sa.matchLetterCase,
                                      correctMappings: nil))
        case .multipleChoice(let mc):
            let answerOptionsMapped: [DTO.AnswerOptionWithSolution] = (mc.answerOptions ?? []).map {
                DTO.AnswerOptionWithSolution(value1: $0, value2: .init())
            }
            return .multipleChoice(.init(id: mc.id,
                                         title: mc.title,
                                         text: mc.text,
                                         hint: mc.hint,
                                         points: mc.points,
                                         scoringType: mc.scoringType,
                                         randomizeOrder: mc.randomizeOrder,
                                         invalid: mc.invalid,
                                         _type: .multipleChoice,
                                         explanation: nil,
                                         answerOptions: answerOptionsMapped,
                                         singleChoice: mc.singleChoice))
        }
    }

    var id: Int64? {
        switch self {
        case .dragAndDrop(let question): question.id
        case .multipleChoice(let question): question.id
        case .shortAnswer(let question): question.id
        }
    }
}

public extension DTO.QuizQuestionWithSolution {
    var id: Int64? {
        switch self {
        case .dragAndDrop(let question): question.id
        case .multipleChoice(let question): question.id
        case .shortAnswer(let question): question.id
        }
    }

    var points: Double? {
        switch self {
        case .dragAndDrop(let question): question.points
        case .multipleChoice(let question): question.points
        case .shortAnswer(let question): question.points
        }
    }
}
