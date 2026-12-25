import Foundation

func check(_ condition: Bool, _ message: String) {
    guard condition else {
        print("FAILED: \(message)")
        exit(1)
    }
}

func number(_ text: String, _ separator: String = ".") -> Decimal? {
    AmountExpression.number(text, decimalSeparator: separator)
}

check(number("1,000") == 1000, "grouping comma")
check(number("1,234,567.89") == Decimal(string: "1234567.89"), "grouping with decimals")
check(number("12,50") == Decimal(string: "12.5"), "decimal comma")
check(number("1.234,50") == Decimal(string: "1234.5"), "European grouping")
check(number("0,500") == Decimal(string: "0.5"), "leading zero is a decimal")
check(number("1,250", ",") == Decimal(string: "1.25"), "decimal comma region")
check(number("abc") == nil, "not a number")

check(AmountExpression.evaluate("120+64.50") == Decimal(string: "184.5"), "addition")
check(AmountExpression.evaluate("10+2×3") == 16, "multiplication first")
check(AmountExpression.evaluate("10÷0") == nil, "division by zero")

func typed(_ keys: String) -> String {
    keys.reduce("") { AmountExpression.pressing(String($1), in: $0) }
}
check(typed("0050") == "50", "leading zeros")
check(typed(".5") == "0.5", "leading point")
check(typed("1.2.3") == "1.23", "one point only")
check(typed("1.23456") == "1.234", "three decimals at most")
check(typed("5+×2") == "5×2", "last operator wins")
check(typed("+7") == "7", "no leading operator")
check(typed("12⌫3") == "13", "delete")
check(AmountExpression.completed("12+") == "12", "waiting operator")

print("Build 115 amount tests passed")
