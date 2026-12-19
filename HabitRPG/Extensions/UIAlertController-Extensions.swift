// https://github.com/kickstarter/ios-oss/blob/master/Library/UIAlertController.swift

import UIKit

public extension UIAlertController {

    @objc
    static func alert(title: String? = nil,
                      message: String? = nil,
                      handler: ((UIAlertAction) -> Void)? = nil) -> UIAlertController {
        let alertController = UIAlertController(
            title: title,
            message: message,
            preferredStyle: .alert
        )
        alertController.addAction(UIAlertAction.okAction())

        return alertController
    }

    static func genericError(message: String, title: String = L10n.Errors.error) -> UIAlertController {
        let alertController = UIAlertController(
            title: title,
            message: message,
            preferredStyle: .alert
        )
        alertController.addAction(UIAlertAction.okAction())

        return alertController
    }

    func show(animated flag: Bool = true, completion: (() -> Void)? = nil) {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIViewController()
        window.backgroundColor = UIColor.clear
        window.windowLevel = UIWindow.Level.alert
        window.makeKeyAndVisible()
        window.rootViewController?.present(self, animated: flag, completion: completion)
    }

    @objc
    func setSourceInCenter(_ view: UIView) {
        if let popoverController = popoverPresentationController {
            popoverController.sourceView = view
            popoverController.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
            popoverController.permittedArrowDirections = []
        }
    }
}
