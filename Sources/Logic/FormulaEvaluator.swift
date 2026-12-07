import Foundation

/// Evaluates simple arithmetic formulas over metric keys, e.g. "acyl / free" or "(a + b) * 0.5".
/// Supports + - * / parentheses, unary minus, numbers and identifiers. Returns nil when a variable
/// is missing, on division by zero, or on a syntax error.
struct FormulaEvaluator {
    enum Token: Equatable {
        case number(Double)
        case identifier(String)
        case op(Character)
        case lparen, rparen
    }

    enum FormulaError: Error, Equatable {
        case unexpectedCharacter(Character)
        case unexpectedEnd
        case unexpectedToken
    }

    static func tokenize(_ text: String) throws -> [Token] {
        var tokens: [Token] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }
            if c.isNumber || c == "." {
                var j = i
                while j < chars.count, chars[j].isNumber || chars[j] == "." { j += 1 }
                guard let v = Double(String(chars[i..<j])) else { throw FormulaError.unexpectedCharacter(c) }
                tokens.append(.number(v)); i = j; continue
            }
            if c.isLetter || c == "_" {
                var j = i
                while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" { j += 1 }
                tokens.append(.identifier(String(chars[i..<j]))); i = j; continue
            }
            switch c {
            case "+", "-", "*", "/": tokens.append(.op(c))
            case "(": tokens.append(.lparen)
            case ")": tokens.append(.rparen)
            default: throw FormulaError.unexpectedCharacter(c)
            }
            i += 1
        }
        return tokens
    }

    /// Variable names used by a formula (empty on syntax error).
    static func variables(in formula: String) -> Set<String> {
        guard let tokens = try? tokenize(formula) else { return [] }
        var out = Set<String>()
        for case .identifier(let name) in tokens { out.insert(name) }
        return out
    }

    /// Checks the syntax without needing values. Returns an error message or nil if valid.
    static func validate(_ formula: String) -> String? {
        do {
            var p = Parser(tokens: try tokenize(formula), values: [:], strictVariables: false)
            _ = try p.parseExpression()
            if p.index != p.tokens.count { return "Unexpected text near the end" }
            return nil
        } catch {
            return "Formula isn't valid"
        }
    }

    static func evaluate(_ formula: String, values: [String: Double]) -> Double? {
        guard let tokens = try? tokenize(formula), !tokens.isEmpty else { return nil }
        var parser = Parser(tokens: tokens, values: values, strictVariables: true)
        guard let result = try? parser.parseExpression(), parser.index == tokens.count else { return nil }
        guard let r = result, r.isFinite else { return nil }
        return r
    }

    private struct Parser {
        let tokens: [Token]
        let values: [String: Double]
        let strictVariables: Bool
        var index = 0

        init(tokens: [Token], values: [String: Double], strictVariables: Bool) {
            self.tokens = tokens; self.values = values; self.strictVariables = strictVariables
        }

        // expression := term (('+'|'-') term)*
        mutating func parseExpression() throws -> Double? {
            var lhs = try parseTerm()
            while index < tokens.count, case .op(let o) = tokens[index], o == "+" || o == "-" {
                index += 1
                let rhs = try parseTerm()
                lhs = combine(lhs, rhs) { o == "+" ? $0 + $1 : $0 - $1 }
            }
            return lhs
        }

        // term := factor (('*'|'/') factor)*
        mutating func parseTerm() throws -> Double? {
            var lhs = try parseFactor()
            while index < tokens.count, case .op(let o) = tokens[index], o == "*" || o == "/" {
                index += 1
                let rhs = try parseFactor()
                if o == "/" {
                    if let r = rhs, r == 0 { lhs = strictVariables ? nil : lhs; continue }
                    lhs = combine(lhs, rhs) { $0 / $1 }
                } else {
                    lhs = combine(lhs, rhs) { $0 * $1 }
                }
            }
            return lhs
        }

        // factor := number | identifier | '(' expression ')' | '-' factor
        mutating func parseFactor() throws -> Double? {
            guard index < tokens.count else { throw FormulaError.unexpectedEnd }
            let t = tokens[index]
            index += 1
            switch t {
            case .number(let v): return v
            case .identifier(let name): return strictVariables ? values[name] : 1
            case .op("-"): return try parseFactor().map { -$0 }
            case .lparen:
                let v = try parseExpression()
                guard index < tokens.count, tokens[index] == .rparen else { throw FormulaError.unexpectedEnd }
                index += 1
                return v
            default: throw FormulaError.unexpectedToken
            }
        }

        private func combine(_ a: Double?, _ b: Double?, _ f: (Double, Double) -> Double) -> Double? {
            guard let a, let b else { return nil }
            return f(a, b)
        }
    }
}
