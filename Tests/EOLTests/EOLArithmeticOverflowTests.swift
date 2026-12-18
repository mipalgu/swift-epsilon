//
//  EOLArithmeticOverflowTests.swift
//  EOLTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EpsilonTestSupport
import Testing

@testable import EOL

/// Verifies that EOL integer and floating-point-to-integer arithmetic errors are deterministic
/// across debug, release and unchecked optimisation levels.
@Suite("EOL deterministic arithmetic overflow")
struct EOLArithmeticOverflowTests {
    /// Runs an EOL program with pre-declared runtime variables.
    ///
    /// - Parameters:
    ///   - source: The EOL program text.
    ///   - variables: Runtime values injected into the interpreter scope.
    /// - Returns: The captured standard output.
    /// - Throws: ``EOLError`` if parsing or evaluation fails.
    @inline(never)
    private func run(_ source: String, variables: [String: EOLValue]) async throws -> String {
        let module = try EOLSyntax.parse(source, document: "overflow.eol").get()
        let output = EOLStringOutput()
        let interpreter = EOLInterpreter(output: output)
        for (name, value) in variables { interpreter.declare(name, value) }
        try await interpreter.run(module)
        return output.text
    }

    /// Evaluates a program expected to fail with an arithmetic error.
    ///
    /// - Parameters:
    ///   - source: The EOL program text.
    ///   - variables: Runtime values injected into the interpreter scope.
    @inline(never)
    private func expectArithmeticError(_ source: String, variables: [String: EOLValue]) async {
        do {
            _ = try await run(source, variables: variables)
            Issue.record("Expected EOLError(.arithmetic) for: \(source)")
        } catch let error as EOLError {
            #expect(error.code == EOLDiagnosticCode.arithmetic.rawValue, "Expected .arithmetic, got \(error.code)")
        } catch {
            Issue.record("Expected EOLError, got \(error)")
        }
    }

    @Test("Binary integer overflow and division by zero report arithmetic errors")
    func binaryIntegerOverflow() async {
        await expectArithmeticError("var r = a + b;", variables: ["a": .integer(Int64.max), "b": .integer(1)])
        await expectArithmeticError("var r = a - b;", variables: ["a": .integer(Int64.min), "b": .integer(1)])
        await expectArithmeticError("var r = a * b;", variables: ["a": .integer(Int64.max), "b": .integer(2)])
        await expectArithmeticError("var r = a * b;", variables: ["a": .integer(Int64.min), "b": .integer(-1)])
        await expectArithmeticError("var r = a / b;", variables: ["a": .integer(Int64.min), "b": .integer(-1)])
        await expectArithmeticError("var r = a / b;", variables: ["a": .integer(1), "b": .integer(0)])
        await expectArithmeticError("var r = a.mod(b);", variables: ["a": .integer(1), "b": .integer(0)])
    }

    @Test("Int64.min mod -1 returns integer 0 without overflow")
    func int64MinModMinusOneReturnsIntegerZero() async throws {
        let module = try EOLSyntax.parse("r = a.mod(b);", document: "overflow.eol").get()
        let interpreter = EOLInterpreter(output: EOLStringOutput())
        interpreter.declare("a", .integer(Int64.min))
        interpreter.declare("b", .integer(-1))
        interpreter.declare("r", .undefined)
        try await interpreter.run(module)
        let result = interpreter.variable("r")
        guard case .integer(let value)? = result else {
            Issue.record("Expected .integer(0), got \(String(describing: result))")
            return
        }
        #expect(value == 0)
    }

    @Test("Unary negation and abs on Int64.min report arithmetic errors")
    func unaryNegationAndAbsOverflow() async throws {
        await expectArithmeticError("var r = -a;", variables: ["a": .integer(Int64.min)])
        await expectArithmeticError("var r = a.abs();", variables: ["a": .integer(Int64.min)])
        #expect(try await run("(-a).println();", variables: ["a": .integer(Int64.max)]) == "\(-Int64.max)\n")
        #expect(try await run("a.abs().println();", variables: ["a": .integer(-Int64.max)]) == "\(Int64.max)\n")
        #expect(try await run("a.mod(b).println();", variables: ["a": .integer(Int64.min), "b": .integer(2)]) == "0\n")
    }

    @Test("iota stops cleanly on step overflow")
    func iotaBoundary() async throws {
        let up = try await run(
            "a.iota(b, c).println();",
            variables: ["a": .integer(Int64.max - 1), "b": .integer(Int64.max), "c": .integer(2)])
        #expect(up == "Sequence {\(Int64.max - 1)}\n")
        let down = try await run(
            "a.iota(b, c).println();",
            variables: ["a": .integer(Int64.min + 1), "b": .integer(Int64.min), "c": .integer(-2)])
        #expect(down == "Sequence {\(Int64.min + 1)}\n")
    }

    @Test(
        "Real-to-integer operations reject non-finite and out-of-range reals",
        arguments: [
            Double.nan,
            Double.infinity,
            -Double.infinity,
            1e30,
            -1e30,
            Double(Int64.max),
            Double(Int64.min).nextDown,
        ]
    )
    func realToIntegerOutOfRange(value: Double) async {
        for op in ["floor", "ceiling", "round", "asInteger"] {
            await expectArithmeticError("var r = a.\(op)();", variables: ["a": .real(value)])
        }
    }

    @Test("Real-to-integer operations preserve boundary representable values")
    func realToIntegerRepresentableBoundaries() async throws {
        let minReal = Double(Int64.min)
        let maxInside = Double(Int64.max).nextDown
        let maxInsideInt = Int64(maxInside)
        #expect(try await run("a.floor().println();", variables: ["a": .real(minReal)]) == "\(Int64.min)\n")
        #expect(try await run("a.ceiling().println();", variables: ["a": .real(minReal)]) == "\(Int64.min)\n")
        #expect(try await run("a.round().println();", variables: ["a": .real(minReal)]) == "\(Int64.min)\n")
        #expect(try await run("a.asInteger().println();", variables: ["a": .real(minReal)]) == "\(Int64.min)\n")
        #expect(try await run("a.floor().println();", variables: ["a": .real(maxInside)]) == "\(maxInsideInt)\n")
        #expect(try await run("a.ceiling().println();", variables: ["a": .real(maxInside)]) == "\(maxInsideInt)\n")
        #expect(try await run("a.round().println();", variables: ["a": .real(maxInside)]) == "\(maxInsideInt)\n")
        #expect(try await run("a.asInteger().println();", variables: ["a": .real(maxInside)]) == "\(maxInsideInt)\n")
        #expect(try await run("a.asInteger().println();", variables: ["a": .real(3.7)]) == "3\n")
        #expect(try await run("a.asInteger().println();", variables: ["a": .real(-3.7)]) == "-3\n")
    }
}
