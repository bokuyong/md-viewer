import UIKit

/// 문서 내 검색 막대: 입력창, "n/m" 개수, 이전/다음, 완료.
final class FindBar: UIView {
    let field = UITextField()
    let countLabel = UILabel()
    let prevButton = UIButton(type: .system)
    let nextButton = UIButton(type: .system)
    let doneButton = UIButton(type: .system)
    private(set) var total: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemBackground
        field.placeholder = L("viewer.findPlaceholder")
        field.borderStyle = .roundedRect
        field.returnKeyType = .search
        field.clearButtonMode = .whileEditing
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        countLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        countLabel.textColor = .secondaryLabel
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        prevButton.setImage(UIImage(systemName: "chevron.up"), for: .normal)
        prevButton.accessibilityLabel = L("viewer.findPrev")
        nextButton.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        nextButton.accessibilityLabel = L("viewer.findNext")
        doneButton.setTitle(L("common.done"), for: .normal)
        doneButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        for b in [prevButton, nextButton, doneButton] { b.setContentHuggingPriority(.required, for: .horizontal) }

        let stack = UIStackView(arrangedSubviews: [field, countLabel, prevButton, nextButton, doneButton])
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
        ])
        setCount(current: 0, total: nil)
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    func setCount(current: Int, total: Int?) {
        self.total = total
        if let total {
            countLabel.text = total == 0 ? L("viewer.findNone") : "\(current)/\(total)"
        } else {
            countLabel.text = ""
        }
        prevButton.isEnabled = (total ?? 0) > 0
        nextButton.isEnabled = (total ?? 0) > 0
    }
}
