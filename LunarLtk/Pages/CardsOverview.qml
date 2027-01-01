// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

import Fk
import Fk.Components.Common
import Fk.Widgets as W

import LunarLtk
import LunarLtk.Components

W.PageBase {
  id: root

  property bool loaded: false
  property bool roomPool: false
  property bool banOnly: false
  readonly property var banned: roomPool ? (Lua.client.disabled_cards ?? []) : Config.disabledCards
  property var roomBans: ({})

  function isBanned(card) {
    return root.roomPool || (card.canDisable && banned.includes(card.name));
  }

  Label {
    anchors.centerIn: gridView
    visible: root.loaded && packages.count === 0
    text: Lua.tr(root.roomPool ? "No banned cards in room" : "No bannable cards")
    font.pixelSize: 16
  }

  Rectangle {
    anchors.fill: listView
    color: "#88EEEEEE"
    radius: 6
  }

  ListView {
    id: listView
    clip: true
    width: root.width < 520 ? 108 : 130
    height: parent.height - 20
    y: 10
    ScrollBar.vertical: ScrollBar {}
    model: ListModel {
      id: packages
    }

    highlight: Rectangle { color: root.banOnly ? "#d3e8e4" : "#E91E63"; radius: 5 }
    highlightMoveDuration: 500

    delegate: Item {
      width: listView.width
      height: 40

      Text {
        text: Lua.tr(name) + (banCount ? "  " + Lua.tr("Prohibit") + " " + banCount : "")
        anchors.centerIn: parent
        width: parent.width - 8
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: 14
        minimumPixelSize: 12
        fontSizeMode: Text.HorizontalFit
        elide: Text.ElideRight
      }

      W.TapHandler {
        onTapped: {
          listView.currentIndex = index;
        }
      }
    }

    onCurrentIndexChanged: { vanishAnim.start(); }
  }

  GridView {
    id: gridView
    clip: true
    width: root.width - listView.width - cardDetail.width - 16
    height: parent.height - 20
    y: 10
    anchors.left: listView.right
    anchors.leftMargin: 8 + (width % 100) / 2
    cellHeight: 140
    cellWidth: 100

    delegate: CardItem {
      id: tile
      autoBack: false
      showDetail: false
      selectable: true
      property int dupCount: 0
      required property var modelData
      dataModel: Ltk.createCardModel(modelData.cid);

      Rectangle {
        anchors.fill: parent
        z: 10
        color: "black"
        opacity: root.isBanned(tile.modelData) ? 0.5 : 0
      }
      GlowText {
        z: 11
        visible: root.isBanned(tile.modelData)
        anchors.centerIn: parent
        text: Lua.tr("Prohibit")
        font.family: Config.li2Name
        font.pixelSize: 36
        font.weight: Font.Medium
        color: "#E4D5A0"
        glow.color: "black"
        glow.spread: 0.3
        glow.radius: 5
      }

      Text {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        text: parent.dupCount ? ("x" + parent.dupCount.toString()) : ""
        font.pixelSize: 36
        color: "white"
        style: Text.Outline
      }

      Component.onCompleted: {
        if (modelData.cards) {
          dataModel.suit = "";
          dataModel.number = 0;
          dataModel.color = "";
          dupCount = modelData.cards.length;
        }
      }

      onClicked: {
        cardDetail.cid = modelData.cid;
        cardDetail.selectedCard = modelData;
        cardDetail.cards = modelData.cards;
        cardDetail.updateCard();
        cardDetail.visible = true;
      }
    }
  }

  ParallelAnimation {
    id: vanishAnim
    PropertyAnimation {
      target: gridView
      property: "opacity"
      to: 0
      duration: 150
      easing.type: Easing.InOutQuad
    }
    PropertyAnimation {
      target: gridView
      property: "y"
      to: 30
      duration: 150
      easing.type: Easing.InOutQuad
    }
    onFinished: {
      if (listView.currentIndex < 0 || listView.currentIndex >= packages.count) return;
      cardDetail.selectedCard = null;
      // cardDetail.visible = false;
      const pkg = listView.model.get(listView.currentIndex).name;
      const idList = root.roomPool ? root.roomBans[pkg] : Ltk.getCards(pkg);
      const cardList = idList.map(id => Ltk.getCardData(id));
      if (root.roomPool) {
        gridView.model = cardList.map(c => ({ name: c.name, extension: pkg, cid: c.cid, canDisable: c.canDisable }));
        appearAnim.start();
        return;
      }

      const groupedCardList = [];
      let groupedCards = {};
      cardList.forEach(c => {
        if (root.banOnly && !c.canDisable) return;
        const name = c.name;
        if (!groupedCards[name]) {
          groupedCardList.push(name);
          groupedCards[name] = [];
        }
        groupedCards[name].push({
          canDisable: c.canDisable,
          cid: c.cid,
          suit: c.suit,
          number: c.number,
        });
      });

      const model = [];
      groupedCardList.forEach(name => {
        const cards = groupedCards[name];
        if (cards.length === 1) {
          model.push({
            name: name,
            extension: pkg,
            canDisable: cards[0].canDisable,
            suit: cards[0].suit,
            number: cards[0].number,
            cid: cards[0].cid,
          });
        } else {
          model.push({
            name: name,
            cid: cards[0].cid,
            cards: cards,
            extension: pkg,
            canDisable: cards[0].canDisable,
          })
        }
      });
      gridView.model = model;
      appearAnim.start();
    }
  }

  SequentialAnimation {
    id: appearAnim
    PauseAnimation { duration: 200 }
    ParallelAnimation {
      PropertyAnimation {
        target: gridView
        property: "opacity"
        to: 1
        duration: 150
        easing.type: Easing.InOutQuad
      }
      PropertyAnimation {
        target: gridView
        property: "y"
        from: 20
        to: 10
        duration: 150
        easing.type: Easing.InOutQuad
      }
    }
  }

  Rectangle {
    id: cardDetail
    visible: true
    property var selectedCard: null
    width: Math.min(310, Math.max(160, root.width - listView.width - 120))
    height: parent.height - 20
    y: 10
    anchors.right: parent.right
    anchors.rightMargin: 10
    color: "#88EEEEEE"
    radius: 8

    property int cid: 1
    property var cards
    function updateCard() {
      const data = Ltk.createCardModel(cid);
      detailFlickable.contentY = 0; // 重置滚动条
      const suitTable = {
        spade: "♠", heart: '<font color="red">♥</font>',
        club: "♣", diamond: '<font color="red">♦</font>',
        nosuit: "无花色",
      }

      if (!cards) {
        detailCard.dataModel = data;
        detailCard.dupCount = 0;
      } else {
        data.color = "";
        data.suit = "";
        data.number = 0;
        detailCard.dataModel = data;
        detailCard.dupCount = cards.length;
      }
      detailCard.known = true;
      cardText.clear();
      cardText.clearSavedText();
      audioRow.clear();
      cardText.append(Lua.tr(":" + data.name));
      root.addCardAudio(data);
      const skills = Ltk.getCard(cid).special_skills || [];
      if (skills.length > 0) {
        cardText.append("<br/>" + Lua.tr("Special card skills:"));
        skills.forEach(t => {
          cardText.append("<b>" + Lua.tr(t) + "</b>: "
            + Lua.tr(":" + t));
        });
      }

      if (cards) {
        cardText.append("<br/>" + Lua.tr("Every suit & number:"));
        cardText.append(cards.map(c => {
          return (suitTable[c.suit] + Ltk.convertNumber(c.number))
        }).join(", "));
      }
    }

    Flickable {
      id: detailFlickable
      flickableDirection: Flickable.VerticalFlick
      contentHeight: detailLayout.height
      width: parent.width - 40
      height: parent.height - 40
      clip: true
      anchors.centerIn: parent
      ScrollBar.vertical: ScrollBar {}

      ColumnLayout {
        id: detailLayout
        width: parent.width

        CardItem {
          id: detailCard
          Layout.alignment: Qt.AlignHCenter
          dataModel: Ltk.createCardModel(1)
          known: false
          showDetail: false
          selectable: true // 卡牌变亮

          property int dupCount: 0
          Text {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            text: parent.dupCount ? ("x" + parent.dupCount.toString()) : ""
            font.pixelSize: 36
            color: "white"
            style: Text.Outline
          }
        }

        TextEdit {
          id: cardText

          property var savedtext: []
          function clearSavedText() {
            savedtext = [];
          }
          Layout.fillWidth: true
          readOnly: true
          selectByKeyboard: true
          selectByMouse: false
          wrapMode: TextEdit.WordWrap
          textFormat: TextEdit.RichText
          font.pixelSize: 16
          onLinkActivated: (link) => {
            if (link === "back") {
              text = savedtext.pop();
            } else {
              savedtext.push(text);
              text = '<a href="back">' + Lua.tr("Click to back") + '</a><br>' + Lua.tr(link);
            }
          }
        }

        GridLayout {
          columns: 2
          Repeater {
            model: ListModel {
              id: audioRow
            }
            Button {
              Layout.fillWidth: true
              contentItem: Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: {
                  if (audioType === "male") {
                    return Lua.tr("Male Audio");
                  } else if (audioType === "female") {
                    return Lua.tr("Female Audio");
                  } else if (audioType === "equip_effect")  {
                    return Lua.tr("Equip Effect Audio");
                  } {
                    return Lua.tr("Equip Use Audio");
                  }
                }
                font.pixelSize: 14
              }
              onClicked: {
                const data = Ltk.getCardData(cardDetail.cid);
                let path;
                if (audioType === "male" || audioType === "female") {
                  path = SkinBank.getAudio(data.name, extension, "card/" + audioType);
                } else if (audioType === "equip_effect") {
                  path = SkinBank.getAudio(data.name, extension, "card");
                } else {
                  Backend.playSound("./audio/card/common/" + extension);
                  return;
                }
                if (path) {
                  Backend.playSound(path);
                }
              }
            }
          }
        }

        Switch {
          Layout.fillWidth: true
          visible: !root.roomPool && !!cardDetail.selectedCard?.canDisable
          text: Lua.tr("Disable Card")
          font.pixelSize: 16
          checked: !!cardDetail.selectedCard && root.banned.includes(cardDetail.selectedCard.name)
          onToggled: {
            const card = cardDetail.selectedCard;
            if (root.roomPool || !card?.canDisable) return;
            const names = Config.disabledCards.filter(n => n !== card.name);
            if (checked) names.push(card.name);
            Config.saveCardBanScheme(names);
          }
        }
      }
    }
  }

  Button {
    text: Lua.tr("Quit")
    anchors.right: parent.right
    visible: root.parent instanceof StackView
    onClicked: {
      App.quitPage();
    }
  }

  function loadAudio(cardName, type, extension, orig_extension) {
    const prefix = AppPath + "/packages/";
    const suffix = cardName + ".mp3";
    let midfix = type + "/";
    if (type === "equip_effect") {
      midfix = "";
    }
    let fname = prefix + extension + "/audio/card/" + midfix + suffix;
    if (Fs.exists(fname)) {
      audioRow.append( { audioType: type, extension: extension } );
    } else {
      fname = prefix + orig_extension + "/audio/card/" + midfix + suffix;
      if (Fs.exists(fname)) {
        audioRow.append( { audioType: type, extension: orig_extension} );
      }
    }
  }

  function addCardAudio(card) {
    const extension = card.extension;
    const orig_extension = Ltk.getCardExtensionByName(card.name);
    loadAudio(card.name, "male", extension, orig_extension);
    loadAudio(card.name, "female", extension, orig_extension);
    if (audioRow.count === 0 && card.type === 3) {
      loadAudio(card.name, "equip_effect", extension, orig_extension);
      if (audioRow.count === 0) {
        let subType = "";
        if (card.subtype === "defensive_ride" || card.subtype === "offensive_ride") {
          subType = "horse";
        } else if (card.subtype === "weapon") {
          subType = "weapon";
        } else {
          subType = "armor";
        }
        audioRow.append( { audioType: "equip_use", extension: subType } );
      }
    }
  }

  function loadPackages() {
    if (loaded) return;
    const packs = Ltk.getAllCardPack(root.banOnly);
    if (root.roomPool) {
      root.roomBans = Ltk.getRoomCardBans() || {};
      packs.sort((a, b) => (root.roomBans[b]?.length ?? 0) - (root.roomBans[a]?.length ?? 0));
    }
    packs.forEach(name => {
      const banCount = root.roomBans[name]?.length ?? 0;
      if (!Config.serverHiddenPacks.includes(name) && (!root.roomPool || banCount > 0)) {
        packages.append({ name, banCount });
      }
    });
    loaded = true;
  }

  Component.onCompleted: {
    loadPackages();
  }
}
