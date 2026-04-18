import Cocoa

struct BackupWindowActions {
    let start: Selector
    let pause: Selector
    let stop: Selector
    let close: Selector
}

struct BackupWindowBindings {
    let hostField: NSTextField
    let portField: NSTextField
    let aeDestinationField: NSTextField
    let aeTitleField: NSTextField
    let skipVerificationCheckbox: NSButton
    let simpleVerificationCheckbox: NSButton
    let progressIndicator: NSProgressIndicator
    let statusLabel: NSTextField
    let startBackupButton: NSButton
    let pauseBackupButton: NSButton
    let stopBackupButton: NSButton
    let closeWindowButton: NSButton
}

enum BackupWindowBuilder {
    /// Creates and returns a configured backup configuration window and its UI bindings.
    /// - Parameters:
    ///   - target: The object assigned as the `target` for action buttons in the window (may be `nil`).
    ///   - actions: A `BackupWindowActions` instance containing selectors to wire to the window's buttons.
    /// - Returns: A tuple containing the configured `NSWindow` and a `BackupWindowBindings` struct with references to the window's controls.
    static func buildWindowProgrammatically(
        target: AnyObject?,
        actions: BackupWindowActions
    ) -> (window: NSWindow, bindings: BackupWindowBindings) {
        let windowRect = NSRect(x: 0, y: 0, width: 500, height: 400)
        let window = NSWindow(
            contentRect: windowRect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Configuração de Backup DICOM"
        window.minSize = windowRect.size
        window.center()
        let bindings = buildInterface(in: window, target: target, actions: actions)
        return (window, bindings)
    }

    /// Builds and installs the backup configuration UI into the provided window and returns handles to the created controls.
    /// - Parameters:
    ///   - window: The NSWindow whose content view will host the interface. Existing subviews are removed and replaced.
    ///   - target: The object assigned as the target for the action buttons (may be `nil`).
    ///   - actions: A `BackupWindowActions` value supplying selectors for the start, pause, stop and close buttons.
    /// - Returns: A `BackupWindowBindings` containing references to the created text fields, checkboxes, progress indicator, status label, and action buttons.
    static func buildInterface(
        in window: NSWindow,
        target: AnyObject?,
        actions: BackupWindowActions
    ) -> BackupWindowBindings {
        let contentView = window.contentView ?? NSView(frame: window.frame)
        contentView.subviews.forEach { $0.removeFromSuperview() }
        window.contentView = contentView

        let labelWidth: CGFloat = 140
        let fieldWidth: CGFloat = 320
        let fieldHeight: CGFloat = 24
        let baseX: CGFloat = 20
        var currentY: CGFloat = 320
        let spacing: CGFloat = 36

        contentView.addSubview(makeLabel("Host:", x: baseX, y: currentY, width: labelWidth, height: fieldHeight))
        let hostField = NSTextField(frame: NSRect(x: baseX + labelWidth + 10, y: currentY, width: fieldWidth, height: fieldHeight))
        contentView.addSubview(hostField)
        currentY -= spacing

        contentView.addSubview(makeLabel("Porta:", x: baseX, y: currentY, width: labelWidth, height: fieldHeight))
        let portField = NSTextField(frame: NSRect(x: baseX + labelWidth + 10, y: currentY, width: fieldWidth, height: fieldHeight))
        contentView.addSubview(portField)
        currentY -= spacing

        contentView.addSubview(makeLabel("AE Title Local:", x: baseX, y: currentY, width: labelWidth, height: fieldHeight))
        let aeTitleField = NSTextField(frame: NSRect(x: baseX + labelWidth + 10, y: currentY, width: fieldWidth, height: fieldHeight))
        contentView.addSubview(aeTitleField)
        currentY -= spacing

        contentView.addSubview(makeLabel("AE Destination:", x: baseX, y: currentY, width: labelWidth, height: fieldHeight))
        let aeDestinationField = NSTextField(frame: NSRect(x: baseX + labelWidth + 10, y: currentY, width: fieldWidth, height: fieldHeight))
        contentView.addSubview(aeDestinationField)
        currentY -= spacing

        let skipVerificationCheckbox = NSButton(frame: NSRect(x: baseX, y: currentY, width: fieldWidth + labelWidth, height: fieldHeight))
        skipVerificationCheckbox.setButtonType(.switch)
        skipVerificationCheckbox.title = "Pular verificação de existência"
        contentView.addSubview(skipVerificationCheckbox)
        currentY -= spacing

        let simpleVerificationCheckbox = NSButton(frame: NSRect(x: baseX, y: currentY, width: fieldWidth + labelWidth, height: fieldHeight))
        simpleVerificationCheckbox.setButtonType(.switch)
        simpleVerificationCheckbox.title = "Usar verificação simplificada (recomendado)"
        contentView.addSubview(simpleVerificationCheckbox)
        currentY -= spacing

        let statusLabel = NSTextField(frame: NSRect(x: baseX, y: currentY, width: fieldWidth + labelWidth, height: fieldHeight))
        statusLabel.isBezeled = false
        statusLabel.drawsBackground = false
        statusLabel.isEditable = false
        statusLabel.isSelectable = false
        statusLabel.stringValue = "Status: aguardando"
        contentView.addSubview(statusLabel)
        currentY -= spacing

        let progressIndicator = NSProgressIndicator(frame: NSRect(x: baseX, y: currentY, width: fieldWidth + labelWidth, height: 20))
        progressIndicator.isIndeterminate = false
        progressIndicator.minValue = 0
        progressIndicator.maxValue = 100
        progressIndicator.doubleValue = 0
        contentView.addSubview(progressIndicator)

        let buttonGap: CGFloat = 8
        let availableWidth = contentView.bounds.width > 0 ? contentView.bounds.width : window.frame.width
        let buttonWidth = floor((availableWidth - (baseX * 2) - (buttonGap * 3)) / 4)
        let buttonHeight: CGFloat = 32
        let buttonY: CGFloat = 20
        func buttonX(_ index: Int) -> CGFloat {
            baseX + CGFloat(index) * (buttonWidth + buttonGap)
        }

        let startButton = NSButton(frame: NSRect(x: buttonX(0), y: buttonY, width: buttonWidth, height: buttonHeight))
        startButton.title = "Iniciar Backup"
        startButton.target = target
        startButton.action = actions.start
        contentView.addSubview(startButton)

        let pauseButton = NSButton(frame: NSRect(x: buttonX(1), y: buttonY, width: buttonWidth, height: buttonHeight))
        pauseButton.title = "Pausar"
        pauseButton.target = target
        pauseButton.action = actions.pause
        pauseButton.isEnabled = false
        pauseButton.isHidden = true
        contentView.addSubview(pauseButton)

        let stopButton = NSButton(frame: NSRect(x: buttonX(2), y: buttonY, width: buttonWidth, height: buttonHeight))
        stopButton.title = "Parar"
        stopButton.target = target
        stopButton.action = actions.stop
        stopButton.isEnabled = false
        stopButton.isHidden = true
        contentView.addSubview(stopButton)

        let closeButton = NSButton(frame: NSRect(x: buttonX(3), y: buttonY, width: buttonWidth, height: buttonHeight))
        closeButton.title = "Fechar"
        closeButton.target = target
        closeButton.action = actions.close
        closeButton.isHidden = true
        contentView.addSubview(closeButton)

        return BackupWindowBindings(
            hostField: hostField,
            portField: portField,
            aeDestinationField: aeDestinationField,
            aeTitleField: aeTitleField,
            skipVerificationCheckbox: skipVerificationCheckbox,
            simpleVerificationCheckbox: simpleVerificationCheckbox,
            progressIndicator: progressIndicator,
            statusLabel: statusLabel,
            startBackupButton: startButton,
            pauseBackupButton: pauseButton,
            stopBackupButton: stopButton,
            closeWindowButton: closeButton
        )
    }

    /// Creates a non-editable, non-selectable `NSTextField` configured as a label with the given title and frame.
    /// - Parameters:
    ///   - title: The text shown in the label.
    ///   - x: The x-coordinate of the label's origin.
    ///   - y: The y-coordinate of the label's origin.
    ///   - width: The label's width.
    ///   - height: The label's height.
    /// - Returns: An `NSTextField` configured as a bezel-less, transparent label.
    private static func makeLabel(_ title: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> NSTextField {
        let label = NSTextField(frame: NSRect(x: x, y: y, width: width, height: height))
        label.stringValue = title
        label.isBezeled = false
        label.drawsBackground = false
        label.isEditable = false
        label.isSelectable = false
        return label
    }
}
