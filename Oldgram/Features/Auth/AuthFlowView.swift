import SwiftUI
import TDLibKit

struct AuthFlowView: View {
    @Environment(TelegramService.self) private var telegram

    var body: some View {
        ZStack {
            TG.plainBackground.ignoresSafeArea()
            content
                .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
        }
    }

    @ViewBuilder private var content: some View {
        if telegram.isEditingPhone {
            PhoneView()
        } else {
            switch telegram.step {
            case .loading, .ready:
                ProgressView()
            case .phone:
                PhoneView()
            case .code(let info):
                CodeView(info: info)
            case .password(let hint):
                PasswordView(hint: hint)
            case .registration:
                RegistrationView()
            case .otherDevice(let link):
                AuthMessageView(title: "Подтвердите вход", text: "Откройте эту ссылку на устройстве, где вы уже вошли:\n\(link)")
            case .unsupported(let text):
                AuthMessageView(title: "Не получилось", text: text)
            }
        }
    }
}

// MARK: - Общие элементы

/// SolidRoundedButtonNode: высота 50, радиус 11, Semibold 17, отступы 24 по бокам и снизу.
struct ContinueButton: View {
    var title = "Продолжить"
    var isLoading = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView().tint(.white)
                } else {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(TG.link))
            .opacity(isEnabled ? 1 : 0.6)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
    }
}

/// Заголовок экранов входа: Semibold/Bold 28 и пояснение Regular 17 по центру, ширина ≤ 306.
struct AuthTitle: View {
    let title: String
    let text: String
    var bold = false

    var body: some View {
        VStack(spacing: 18) {
            Text(title)
                .font(.system(size: 28, weight: bold ? .bold : .semibold))
                .foregroundStyle(TG.primaryText)
                .multilineTextAlignment(.center)
            Text(text)
                .font(.system(size: 17))
                .foregroundStyle(TG.primaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 306)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
    }
}

/// Раскладка layoutAuthorizationItems: блок по центру свободной высоты (минус 80 снизу), кнопка у клавиатуры.
struct AuthLayout<Top: View, Content: View, Bottom: View>: View {
    @ViewBuilder var top: Top
    @ViewBuilder var content: Content
    @ViewBuilder var bottom: Bottom

    var body: some View {
        VStack(spacing: 0) {
            top
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                content
                Spacer(minLength: 0)
                Color.clear.frame(height: 40)
            }
            bottom
        }
    }
}

struct AuthError: View {
    let text: String?
    var body: some View {
        if let text {
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(TG.destructive)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, 14)
        }
    }
}

// MARK: - Номер

struct PhoneView: View {
    @Environment(TelegramService.self) private var telegram
    @State private var code = ""
    @State private var digits = ""
    @State private var mask: String?
    @State private var country: CountryInfo?
    @State private var showsCountries = false
    @State private var didPrefill = false
    @FocusState private var focus: Field?

    private enum Field { case code, number }

    var body: some View {
        AuthLayout {
            if telegram.isEditingPhone {
                HStack {
                    NavTextButton(title: "Отмена") { telegram.isEditingPhone = false }
                    Spacer()
                }
                .frame(height: 44)
            }
        } content: {
            VStack(spacing: 0) {
                AuthTitle(title: "Ваш телефон", text: "Проверьте код страны и введите свой номер телефона.", bold: true)
                    .padding(.top, 18)
                countryAndPhone
                    .padding(.top, 30)
                AuthError(text: telegram.errorText)
            }
        } bottom: {
            ContinueButton(isLoading: telegram.isBusy) { submit() }
                .disabled(digits.count < 5 || code.isEmpty || telegram.isBusy)
        }
        .sheet(isPresented: $showsCountries) {
            CountryPicker(countries: telegram.countries) { picked in
                country = picked
                code = picked.callingCodes.first ?? code
                showsCountries = false
                focus = .number
                Task { await updateMask() }
            }
        }
        .onAppear {
            focus = .number
            prefill()
        }
        .onChange(of: telegram.countries.count) { _, _ in prefill() }
        .onChange(of: telegram.detectedCountryCode) { _, _ in prefill() }
    }

    /// 115pt: кнопка страны 67 (линия сверху, снизу — с «клювиком» под кодом), поле номера 57.
    private var countryAndPhone: some View {
        ZStack(alignment: .topLeading) {
            PhoneLines()
                .stroke(TG.separator, lineWidth: TG.pixel)
                .frame(height: 115)

            Button { showsCountries = true } label: {
                HStack {
                    Text(countryTitle)
                        .font(.system(size: 20))
                        .foregroundStyle(TG.link)
                        .lineLimit(1)
                    Spacer()
                    Image("DisclosureArrow")
                        .renderingMode(.template)
                        .foregroundStyle(TG.disclosureArrow)
                }
                .padding(.leading, 24)
                .padding(.trailing, 27)
                .frame(height: 57)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("+")
                    TextField("", text: $code)
                        .keyboardType(.numberPad)
                        .focused($focus, equals: .code)
                        .onChange(of: code) { _, new in
                            let clean = String(new.filter(\.isNumber).prefix(4))
                            if clean != new { code = clean }
                            matchCountry()
                            Task { await updateMask() }
                        }
                }
                .font(.system(size: 20).monospacedDigit())
                .foregroundStyle(TG.primaryText)
                .multilineTextAlignment(.center)
                .frame(width: 71)
                .padding(.leading, 18)

                ZStack(alignment: .leading) {
                    // Серая маска «00 000 00 00» под набранными цифрами, как PhoneInputNode.mask.
                    if let mask {
                        Text(maskOverlay(mask))
                            .font(.system(size: 20).monospacedDigit())
                    } else if digits.isEmpty {
                        Text("Номер телефона")
                            .font(.system(size: 20))
                            .foregroundStyle(TG.placeholderText)
                    }
                    TextField("", text: Binding(get: { formatted }, set: { digits = String($0.filter(\.isNumber).prefix(17)) }))
                        .font(.system(size: 20).monospacedDigit())
                        .foregroundStyle(TG.primaryText)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                        .focused($focus, equals: .number)
                }
                .padding(.leading, 18)
                .padding(.trailing, 24)
            }
            .frame(height: 57)
            .offset(y: 58)
        }
        .frame(height: 115)
    }

    private var countryTitle: String {
        guard let country else { return "Страна" }
        return "\(country.flagEmoji) \(Self.localizedName(country))"
    }

    private var formatted: String {
        guard let mask else { return digits }
        var out = ""
        var it = digits.makeIterator()
        var next = it.next()
        for ch in mask {
            guard let d = next else { break }
            if ch == "-" { out.append(d); next = it.next() } else { out.append(ch) }
        }
        while let d = next { out.append(d); next = it.next() }
        return out
    }

    private func maskOverlay(_ mask: String) -> AttributedString {
        let typed = formatted.count
        var result = AttributedString()
        for (i, ch) in mask.enumerated() {
            var piece = AttributedString(String(ch == "-" ? "0" : ch))
            piece.foregroundColor = i < typed ? .clear : TG.placeholderText
            result += piece
        }
        return result
    }

    private func prefill() {
        guard !didPrefill, !telegram.countries.isEmpty else { return }
        let region = telegram.detectedCountryCode ?? Locale.current.region?.identifier
        guard let found = telegram.countries.first(where: { $0.countryCode == region }) else { return }
        didPrefill = true
        country = found
        code = found.callingCodes.first ?? ""
        Task { await updateMask() }
    }

    private func matchCountry() {
        guard country?.callingCodes.contains(code) != true else { return }
        country = telegram.countries.first { $0.callingCodes.contains(code) }
    }

    private func updateMask() async {
        guard !code.isEmpty, let info = await telegram.phoneInfo(code) else { mask = nil; return }
        let m = info.formattedPhoneNumber
        mask = m.contains("-") ? m : nil
    }

    private func submit() {
        guard digits.count >= 5 else { return }
        Task { await telegram.submitPhone("+" + code + digits) }
    }

    static func localizedName(_ c: CountryInfo) -> String {
        Locale(identifier: "ru_RU").localizedString(forRegionCode: c.countryCode) ?? c.name
    }
}

/// Линии из countryButtonBackground и phoneInputBackground.
struct PhoneLines: Shape {
    func path(in r: CGRect) -> Path {
        let inset: CGFloat = 24, arrow: CGFloat = 10, half = TG.pixel / 2
        var p = Path()
        p.move(to: CGPoint(x: inset, y: half))
        p.addLine(to: CGPoint(x: r.width - inset, y: half))

        let y = 67 - arrow - half
        p.move(to: CGPoint(x: r.width - inset, y: y))
        p.addLine(to: CGPoint(x: 69, y: y))
        p.addLine(to: CGPoint(x: 69 - arrow, y: 67 - half))
        p.addLine(to: CGPoint(x: 69 - arrow * 2, y: y))
        p.addLine(to: CGPoint(x: inset, y: y))

        let phoneTop: CGFloat = 115 - 57
        p.move(to: CGPoint(x: inset, y: 115 - half))
        p.addLine(to: CGPoint(x: r.width - inset, y: 115 - half))
        p.move(to: CGPoint(x: 94 + half, y: phoneTop + 57 - 9))
        p.addLine(to: CGPoint(x: 94 + half, y: phoneTop + 8))
        return p
    }
}

struct CountryPicker: View {
    let countries: [CountryInfo]
    let onPick: (CountryInfo) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var filtered: [CountryInfo] {
        let all = countries.sorted { PhoneView.localizedName($0) < PhoneView.localizedName($1) }
        guard !query.isEmpty else { return all }
        return all.filter {
            PhoneView.localizedName($0).localizedCaseInsensitiveContains(query)
                || $0.name.localizedCaseInsensitiveContains(query)
                || $0.callingCodes.contains { $0.hasPrefix(query.filter(\.isNumber)) && !query.filter(\.isNumber).isEmpty }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TGNavigationBar(title: "Страна", leading: {
                NavTextButton(title: "Отмена") { dismiss() }
            }, trailing: { EmptyView() }, bottom: {
                TextField("Поиск", text: $query)
                    .font(.system(size: 17))
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(TG.searchField))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 9)
            })
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filtered, id: \.countryCode) { c in
                        Button { onPick(c) } label: {
                            HStack {
                                Text("\(c.flagEmoji) \(PhoneView.localizedName(c))")
                                    .font(.system(size: 17))
                                    .foregroundStyle(TG.primaryText)
                                Spacer()
                                Text("+" + (c.callingCodes.first ?? ""))
                                    .font(.system(size: 17))
                                    .foregroundStyle(TG.secondaryText)
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) { Hairline().padding(.leading, 16) }
                    }
                }
            }
            .background(TG.plainBackground)
        }
    }
}

// MARK: - Код

struct CodeView: View {
    @Environment(TelegramService.self) private var telegram
    let info: TelegramService.CodeInfo
    @State private var code = ""
    @State private var secondsLeft = 0
    @FocusState private var focused: Bool

    private var length: Int { info.length ?? 5 }

    var body: some View {
        AuthLayout {
            HStack {
                Button { telegram.isEditingPhone = true } label: {
                    HStack(spacing: 6) {
                        BackArrowShape().fill(TG.accent).frame(width: 13, height: 22)
                        Text("Назад").font(.system(size: 17)).foregroundStyle(TG.accent)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 44)
                }
                .buttonStyle(.plain)
                Spacer()
            }
        } content: {
            VStack(spacing: 0) {
                AuthTitle(title: "Введите код", text: info.explanation)
                    .padding(.top, 18)
                Text(formattedPhone)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(TG.primaryText)
                    .padding(.top, 6)
                CodeBoxes(code: code, length: length, isFocused: focused, failed: telegram.errorText != nil)
                    .padding(.top, 30)
                    .onTapGesture { focused = true }
                    .background {
                        TextField("", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .focused($focused)
                            .opacity(0.02)
                            .onChange(of: code) { _, new in
                                let clean = String(new.filter(\.isNumber).prefix(length))
                                if clean != new { code = clean }
                                if clean.count == length { submit() }
                            }
                    }
                AuthError(text: telegram.errorText)
                nextOption
                    .padding(.top, 50)
            }
        } bottom: {
            EmptyView()
        }
        .onAppear { focused = true }
        .task(id: info) {
            secondsLeft = info.timeout
            while secondsLeft > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                secondsLeft -= 1
            }
        }
    }

    private var formattedPhone: String {
        info.phone.hasPrefix("+") ? info.phone : "+" + info.phone
    }

    @ViewBuilder private var nextOption: some View {
        if info.canResend {
            if secondsLeft > 0 {
                Text("Отправим SMS через \(secondsLeft / 60):\(String(format: "%02d", secondsLeft % 60))")
                    .font(.system(size: 17))
                    .foregroundStyle(TG.secondaryText)
            } else {
                Button("Не получили код?") { Task { await telegram.resendCode() } }
                    .font(.system(size: 17))
                    .foregroundStyle(TG.link)
            }
        }
    }

    private func submit() {
        guard !code.isEmpty, !telegram.isBusy else { return }
        Task {
            await telegram.submitCode(code)
            if telegram.errorText != nil { code = "" }
        }
    }
}

/// CodeInputView: ячейки 51pt (44 на узких экранах при 6+ цифрах), ширина 24/28 высоты,
/// промежуток 15, радиус 15, рамка 1pt+пиксель: неактивная — separator, текущая — акцент, ошибка — красная.
struct CodeBoxes: View {
    let code: String
    let length: Int
    let isFocused: Bool
    let failed: Bool

    var body: some View {
        let compact = UIScreen.main.bounds.width <= 375 && length > 5
        let height: CGFloat = compact ? 44 : 51
        let width = floor(24 * height / 28)
        let chars = Array(code)
        HStack(spacing: 15) {
            ForEach(0 ..< length, id: \.self) { i in
                let active = isFocused && i == min(chars.count, length - 1)
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(failed ? TG.destructive : (active ? TG.link : TG.separator), lineWidth: 1 + TG.pixel)
                    .frame(width: width, height: height)
                    .overlay {
                        if i < chars.count {
                            Text(String(chars[i]))
                                .font(.system(size: floor(13 * height / 28), design: .monospaced))
                                .foregroundStyle(TG.primaryText)
                                .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(duration: 0.3), value: chars.count)
            }
        }
    }
}

// MARK: - Пароль

struct PasswordView: View {
    @Environment(TelegramService.self) private var telegram
    let hint: String
    @State private var password = ""
    @FocusState private var focused: Bool

    var body: some View {
        AuthLayout {
            EmptyView()
        } content: {
            VStack(spacing: 0) {
                AuthTitle(title: "Введите пароль", text: "Ваш аккаунт защищён дополнительным паролем.")
                UnderlinedField(placeholder: hint.isEmpty ? "Пароль" : hint, text: $password, secure: true)
                    .focused($focused)
                    .onSubmit(submit)
                    .padding(.top, 30)
                AuthError(text: telegram.errorText)
            }
        } bottom: {
            ContinueButton(isLoading: telegram.isBusy) { submit() }
                .disabled(password.isEmpty || telegram.isBusy)
        }
        .onAppear { focused = true }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        Task { await telegram.submitPassword(password) }
    }
}

/// Поле 44pt, Regular 20, ширина «экран − 88», линия снизу «экран − 48» — как textField в экранах кода и пароля.
struct UnderlinedField: View {
    let placeholder: String
    @Binding var text: String
    var secure = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if secure {
                    SecureField("", text: $text, prompt: Text(placeholder).foregroundColor(TG.placeholderText))
                        .textContentType(.password)
                } else {
                    TextField("", text: $text, prompt: Text(placeholder).foregroundColor(TG.placeholderText))
                }
            }
            .font(.system(size: 20))
            .frame(height: 44)
            .padding(.horizontal, 20)
            Hairline()
        }
        .padding(.horizontal, 24)
    }
}

// MARK: - Регистрация

struct RegistrationView: View {
    @Environment(TelegramService.self) private var telegram
    @State private var firstName = ""
    @State private var lastName = ""

    var body: some View {
        AuthLayout {
            EmptyView()
        } content: {
            VStack(spacing: 0) {
                AuthTitle(title: "Ваше имя", text: "Введите имя и фамилию.")
                UnderlinedField(placeholder: "Имя", text: $firstName)
                    .textContentType(.givenName)
                    .padding(.top, 30)
                UnderlinedField(placeholder: "Фамилия (необязательно)", text: $lastName)
                    .textContentType(.familyName)
                AuthError(text: telegram.errorText)
            }
        } bottom: {
            ContinueButton(isLoading: telegram.isBusy) {
                Task { await telegram.register(firstName: firstName, lastName: lastName) }
            }
            .disabled(firstName.trimmingCharacters(in: .whitespaces).isEmpty || telegram.isBusy)
        }
    }
}

struct AuthMessageView: View {
    let title: String
    let text: String

    var body: some View {
        VStack {
            Spacer()
            AuthTitle(title: title, text: text)
                .textSelection(.enabled)
            Spacer()
        }
    }
}
