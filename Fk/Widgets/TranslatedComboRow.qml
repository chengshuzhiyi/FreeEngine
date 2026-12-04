pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

import Fk

ActionRow {
  id: root

  property var model: []
  property string value
  // property var currentIndex

  suffixMaximumWidth: width * 0.55

  onValueChanged: {
    setCurrentIndex(model.indexOf(value));
  }

  suffixComponent: ComboBox {
    id: combo
    model: root.model
    editable: false
    displayText: Lua.tr(currentText)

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
      if (items && items.length !== undefined) {
        for (let i = 0; i < items.length; ++i) {
          optionMetrics.text = Lua.tr(String(items[i]));
          if (optionMetrics.advanceWidth > maxW) {
            maxW = optionMetrics.advanceWidth;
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

    Component.onCompleted: {
      if (root.value && root.model && root.model.indexOf) {
        const idx = root.model.indexOf(root.value);
        if (idx >= 0 && combo.currentIndex !== idx) {
          combo.currentIndex = idx;
        }
      }
      combo.updateMeasuredWidth();
    }
    onFontChanged: combo.updateMeasuredWidth()
    onDisplayTextChanged: {
      if (combo.measuredOptionWidth === 0) {
        combo.updateMeasuredWidth();
      }
    }

    Connections {
      target: root
      function onModelChanged() {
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

    popup: Popup {
      id: comboPopup
      y: combo.height - 1
      width: Math.max(
        combo.width,
        Math.min(Math.max(combo.width, root.width * 0.8), combo.measuredOptionWidth + 56)
      )
      x: combo.width - width
      height: Math.min(
        contentItem.implicitHeight + topPadding + bottomPadding,
        combo.Window.height - topMargin - bottomMargin
      )
      padding: 1

      contentItem: ListView {
        id: popupList
        clip: true
        implicitHeight: contentHeight
        model: combo.popup.visible ? combo.delegateModel : null
        currentIndex: combo.highlightedIndex

        delegate: ItemDelegate {
          required property var modelData
          width: popupList.width
          text: Lua.tr(modelData)
        }

        ScrollIndicator.vertical: ScrollIndicator { }
      }

      background: Rectangle {
        border.color: "#21be2b"
        radius: 2
      }
    }

    onCurrentIndexChanged: {
      if (model && model.length > 0) {
        root.value = model[currentIndex] ?? model[0];
      }
    }
  }

  function setCurrentIndex(idx) {
    if (suffixLoader.item) {
      suffixLoader.item.currentIndex = idx >= 0 ? idx : 0;
    }
  }

  onClicked: {
    const cbox = root.suffixLoader.item;
    if (cbox) {
      cbox.popup.open();
    }
  }
}
