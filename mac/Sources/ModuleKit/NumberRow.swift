import SwiftUI

/// A number with its unit, to be typed or stepped.
public struct NumberRow: View {
  private let title: String
  private let help: String
  private let unit: String
  private let range: ClosedRange<Double>
  private let step: Double
  @Binding private var number: Double

  public init(
    _ title: String, help: String, number: Binding<Double>, unit: String,
    range: ClosedRange<Double>, step: Double
  ) {
    self.title = title
    self.help = help
    self.unit = unit
    self.range = range
    self.step = step
    _number = number
  }

  public var body: some View {
    LabeledContent {
      HStack(spacing: 4) {
        TextField(title, value: $number, format: .number.precision(.fractionLength(0...1)))
          .labelsHidden()
          .multilineTextAlignment(.trailing)
          .frame(width: 60)
        Text(unit).frame(width: 24, alignment: .leading)
        Stepper(title, value: $number, in: range, step: step)
          .labelsHidden()
          .accessibilityValue("\(number.formatted()) \(unit)")
      }
    } label: {
      Text(title)
      Text(
        "\(help) From \(range.lowerBound.formatted()) to \(range.upperBound.formatted()) \(unit).")
    }
  }
}
