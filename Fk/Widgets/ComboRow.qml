pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

ActionRow {
  id: root

  property var model
  property var currentValue
  property alias value: root.currentValue
  // property var currentIndex
  property string textRole

  suffixMaximumWidth: width * 0.55

  suffixComponent: ComboBox {
    id: combo
    model: root.model
    editable: false
    textRole: root.textRole

    property real measuredOptionWidth: 0
    readonly property real preferredBoxWidth: Math.max(
      120,
      combo.measuredOptionWidth + Math.max(56, Math.ceil(combo.leftPadding + combo.rightPadding) + 12)
    )

    TextMetrics {
      id: optionMetrics
      font: combo.font
    }

    function updateMeasuredWidth() {
      let maxW = 0;
      const items = root.model;
      const role = root.textRole;
      if (items) {
        if (items instanceof ListModel) {
          for (let i = 0; i < items.count; ++i) {
            const entry = items.get(i);
            const label = role && entry ? entry[role] : entry;
            if (label !== undefined && label !== null) {
              optionMetrics.text = String(label);
              if (optionMetrics.advanceWidth > maxW) {
                maxW = optionMetrics.advanceWidth;
              }
            }
          }
        } else if (items.length !== undefined) {
          for (let i = 0; i < items.length; ++i) {
            const entry = items[i];
            const label = role && entry && typeof entry === "object" ? entry[role] : entry;
            if (label !== undefined && label !== null) {
              optionMetrics.text = String(label);
              if (optionMetrics.advanceWidth > maxW) {
                maxW = optionMetrics.advanceWidth;
              }
            }
          }
        }
      }
      if (combo.displayText) {
        optionMetrics.text = combo.displayText;
        if (optionMetrics.advanceWidth > maxW) {
          maxW = optionMetrics.advanceWidth;
        }
      }
      const nextWidth = Math.ceil(maxW);
      if (combo.measuredOptionWidth !== nextWidth) {
        combo.measuredOptionWidth = nextWidth;
      }
    }

    Component.onCompleted: combo.updateMeasuredWidth()
    onFontChanged: combo.updateMeasuredWidth()
    onDisplayTextChanged: combo.updateMeasuredWidth()

    Connections {
      target: root
      function onModelChanged() {
        combo.updateMeasuredWidth();
      }
      function onTextRoleChanged() {
        combo.updateMeasuredWidth();
      }
    }

    Connections {
      target: (root.model instanceof ListModel) ? root.model : null
      function onCountChanged() {
        combo.updateMeasuredWidth();
      }
    }

    contentItem: Text {
      text: combo.displayText
      font: combo.font
      opacity: combo.enabled ? 1.0 : 0.3
      horizontalAlignment: Text.AlignRight
      verticalAlignment: Text.AlignVCenter
      elide: Text.ElideRight
    }

    background: Rectangle {
      color: "transparent"
      implicitHeight: root.height - 16
      implicitWidth: combo.preferredBoxWidth
    }

    onCurrentIndexChanged: {
      if (model instanceof ListModel) {
        root.currentValue = model.get(currentIndex);
      } else if (model) {
        root.currentValue = model[currentIndex];
      }
    }
  }

  function setCurrentIndex(idx) {
    if (suffixLoader.item) {
      suffixLoader.item.currentIndex = idx;
    }
  }

  onClicked: {
    const cbox = root.suffixLoader.item;
    if (cbox) {
      cbox.popup.open();
    }
  }
}


