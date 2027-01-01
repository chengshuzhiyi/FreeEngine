// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Fk
import Fk.Components.Settings as S

S.Page {
  S.Panel {
    title: Lua.tr("Playing cards")
    symbol: "game"
    S.Toggle { label: "Enable Super Drag"; configKey: "enableSuperDrag" }
    S.Divider {}
    S.Toggle { label: "Auto select the only target"; configKey: "autoTarget" }
    S.Divider {}
    S.Toggle {
      label: "Do not use nullification to own one-target trick"
      configKey: "noSelfNullification"
    }
  }
  S.Panel {
    title: Lua.tr("Card display")
    symbol: "grid"
    S.Toggle { label: "Hide unselectable cards"; configKey: "hideUseless" }
    S.Divider {}
    S.Toggle { label: "Rotate table card"; configKey: "rotateTableCard" }
    S.Divider {}
    S.Toggle { label: "Card tracker optimized"; configKey: "cardTrackerOptimized" }
  }
  S.Panel {
    title: Lua.tr("Privacy and invitations")
    symbol: "lock"
    S.Toggle { label: "Hide Screen Name"; configKey: "hideScreenName" }
    S.Divider {}
    S.Toggle {
      objectName: "hideAllTitlesSetting"
      label: "Hide all player titles"
      configKey: "hideAllTitles"
    }
    S.Divider {}
    S.Toggle {
      objectName: "blockRoomInvitationsSetting"
      label: "Block all room invitations"
      detail: RoomInvites.networkEnabled ? Lua.tr("help: Block all room invitations")
                                        : Lua.tr("Room invitations are unavailable on this server")
      value: RoomInvites.blocked
      enabled: RoomInvites.networkEnabled && !RoomInvites.settingPending
      onClicked: RoomInvites.setBlocked(!RoomInvites.blocked)
    }
  }
  S.Panel {
    title: Lua.tr("Character skins")
    symbol: "image"
    S.Toggle { label: "Ban Change Skins"; configKey: "banChangeSkin" }
    S.Divider {}
    S.Toggle { label: "Let Skin Pause"; configKey: "letSkinPause" }
    S.Divider {}
    S.Toggle { label: "Reduce MJS Effects"; configKey: "reduceMjsEffects" }
  }
}
