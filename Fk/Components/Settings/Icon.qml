// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Shapes

Item {
  id: icon
  required property string name
  property color color: Theme.jade
  property int size: 18
  implicitWidth: size
  implicitHeight: size

  Shape {
    width: 24
    height: 24
    anchors.centerIn: parent
    scale: icon.size / 24
    ShapePath {
      fillColor: "transparent"
      strokeColor: icon.color
      strokeWidth: 1.8
      capStyle: ShapePath.RoundCap
      joinStyle: ShapePath.RoundJoin
      PathSvg {
        path: {
          switch (icon.name) {
            case "palette": return "M12 3A9 9 0 1 0 12 21H14Q17 21 15 18Q13 15 17 15H19Q22 15 21 10Q19 3 12 3ZM7 11H7.2M11 7H11.2M16 8H16.2M8 16H8.2"
            case "flower": return "M12 8C5 0 1 10 8 12C-1 16 8 24 12 16C16 24 25 16 16 12C23 10 19 0 12 8ZM10 12A2 2 0 1 0 14 12A2 2 0 1 0 10 12"
            case "lantern": return "M12 2V5M7 5H17M7 17H17M12 17V22M7 5Q2 11 7 17M17 5Q22 11 17 17M11 5Q8 11 11 17M13 5Q16 11 13 17"
            case "orbit": return "M5 12A7 7 0 1 1 7 17M6 10C-6 21 10 18 19 11Q26 4 17 7M7 17Q15 23 19 12"
            case "spark": return "M10 3Q10 12 2 12Q10 12 10 21Q10 12 18 12Q10 12 10 3M19 3V9M16 6H22"
            case "moon": return "M19 16A9 9 0 0 1 8 4A9 9 0 1 0 19 16ZM17 2Q17 7 12 7Q17 7 17 12Q17 7 22 7Q17 7 17 2Z"
            case "pen": return "M14.5 5.5L18.5 9.5M4 16L16.5 3.5Q18 2 19.5 3.5L20.5 4.5Q22 6 20.5 7.5L8 20L3 21ZM13 21H21"
            case "profile": return "M16 7A4 4 0 1 1 8 7A4 4 0 1 1 16 7ZM4 21Q4 14 12 14Q20 14 20 21Z"
            case "image": return "M5 3H19Q21 3 21 5V19Q21 21 19 21H5Q3 21 3 19V5Q3 3 5 3ZM3 17L9 11L14 16L17 13L21 17M17 8A1.5 1.5 0 1 1 14 8A1.5 1.5 0 1 1 17 8Z"
            case "audio": return "M3 16V12A9 9 0 1 1 21 12V16M3 13H7V21H5Q3 21 3 19ZM21 13H17V21H19Q21 21 21 19Z"
            case "game": return "M7 5Q3 5 2 15Q1 23 7 17L9 15H15L17 17Q23 23 22 15Q21 5 17 5ZM8 9V13M6 11H10M15 12H15.2M18 10H18.2"
            case "grid": return "M3 3H10V10H3ZM14 3H21V10H14ZM3 14H10V21H3ZM14 14H21V21H14Z"
            case "box": return "M12 2L21 7V17L12 22L3 17V7ZM3 7L12 12L21 7M12 12V22M7.5 4.5L16.5 9.5"
            case "lock": return "M6 10H18Q20 10 20 12V19Q20 21 18 21H6Q4 21 4 19V12Q4 10 6 10ZM7 10V7A5 5 0 1 1 17 7V10M12 14V17"
            case "badge": return "M3 6L8 10L12 4L16 10L21 6L19 16H5ZM6 20H18"
            case "close": return "M5 5L19 19M5 19L19 5"
            case "back": return "M10 5L3 12L10 19M3 12H21"
            case "switchMode": return "M3 8H20L16 4M21 16H4L8 20"
            case "check": return "M4 12L10 18L21 6"
            case "reset": return "M4 10A8.5 8.5 0 1 1 5 17M4 4V10H10"
            case "music": return "M9 17V6L21 3V15M9 17A3.5 3 0 1 1 2 17A3.5 3 0 1 1 9 17M21 15A3.5 3 0 1 1 14 15A3.5 3 0 1 1 21 15"
            case "volume": return "M3 9H7L12 5V19L7 15H3ZM16 9Q19 12 16 15M19 6Q25 12 19 18"
            case "mute": return "M3 9H7L12 5V19L7 15H3ZM16 9L22 15M16 15L22 9"
            case "message": return "M3 5H21V17H10L5 21V17H3ZM7 9H17M7 13H13"
            case "language": return "M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12ZM2 12H22M12 2Q4 12 12 22Q20 12 12 2"
            case "clock": return "M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12ZM12 6V12L16 14"
            case "search": return "M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10ZM15 15L21 21"
            case "smile": return "M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12M8 10H8.3M16 10H16.3M8 14Q12 19 16 14"
            case "send": return "M3 11L21 3L15 21L11 14L3 11ZM11 14L21 3"
            default: return ""
          }
        }
      }
    }
  }
}
