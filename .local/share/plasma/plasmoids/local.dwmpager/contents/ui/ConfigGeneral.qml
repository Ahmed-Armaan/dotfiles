import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

KCM.SimpleKCM {
    property alias cfg_hideEmpty: hideEmpty.checked
    property alias cfg_look: look.currentIndex

    Kirigami.FormLayout {
        QQC2.ComboBox {
            id: look
            Kirigami.FormData.label: "Style:"
            model: ["Dots", "Soft numbers", "Underlined numbers", "App icons"]
        }
        QQC2.CheckBox {
            id: hideEmpty
            text: "Hide empty desktops"
        }
    }
}
