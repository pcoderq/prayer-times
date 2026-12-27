import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: prayerPanel
  moduleName: "digordi.prayer-times"
  manageIpc: false

  property var hostWidget: null
  property var anchorItem: null
  readonly property var h: hostWidget

  property int cursorIndex: -1
  property bool editingLocation: false
  property var locationSuggestions: []
  property int suggestionIndex: 0
  property string geocodePendingQuery: ""
  property string geocodeActiveQuery: ""

  readonly property string geocoderUserAgent: "omarchy-shell (+https://github.com/omacom/omarchy)"
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function switchPanel(direction) {
    if (prayerPanel.bar && typeof prayerPanel.bar.switchPanelFrom === "function") {
      return prayerPanel.bar.switchPanelFrom(prayerPanel.hostWidget || prayerPanel, direction)
    }
    return false
  }

  function moveCursor(dy) {
    if (dy === 0 || !prayerPanel.h || !prayerPanel.h.today) return
    var total = Model.NOTIFY_KEYS.length
    if (prayerPanel.cursorIndex < 0) {
      var nextIdx = Model.NOTIFY_KEYS.indexOf(prayerPanel.h.nextKey)
      prayerPanel.cursorIndex = nextIdx >= 0 ? nextIdx : 0
      return
    }
    prayerPanel.cursorIndex = Math.max(0, Math.min(total - 1, prayerPanel.cursorIndex + dy))
  }

  function activateCursor() {
    if (!prayerPanel.h) return
    if (prayerPanel.cursorIndex < 0 || prayerPanel.cursorIndex >= Model.NOTIFY_KEYS.length) return
    prayerPanel.h.toggleNotify(Model.NOTIFY_KEYS[prayerPanel.cursorIndex])
  }

  function startEditingLocation() {
    prayerPanel.editingLocation = true
    prayerPanel.locationSuggestions = []
    prayerPanel.suggestionIndex = 0
    Qt.callLater(function() {
      var field = keyboardPanel.loadedContent ? keyboardPanel.loadedContent.locationField : null
      if (!field) return
      field.text = ""
      field.forceActiveFocus()
    })
  }

  function cancelEditingLocation() {
    geocodeDebounce.stop()
    prayerPanel.editingLocation = false
    prayerPanel.locationSuggestions = []
    prayerPanel.suggestionIndex = 0
    prayerPanel.geocodePendingQuery = ""
    Qt.callLater(function() {
      if (prayerPanel.opened && keyboardPanel.loadedContent) {
        keyboardPanel.loadedContent.forceActiveFocus()
      }
    })
  }

  function requestGeocode() {
    var field = keyboardPanel.loadedContent ? keyboardPanel.loadedContent.locationField : null
    if (!field || !prayerPanel.editingLocation) return
    var query = String(field.text || "").trim()
    if (query.length < 2) {
      prayerPanel.locationSuggestions = []
      prayerPanel.suggestionIndex = 0
      prayerPanel.geocodePendingQuery = ""
      return
    }
    prayerPanel.geocodePendingQuery = query
    if (!geocodeProc.running) startGeocode()
  }

  function startGeocode() {
    prayerPanel.geocodeActiveQuery = prayerPanel.geocodePendingQuery
    if (prayerPanel.geocodeActiveQuery.length < 2) return
    var url = Model.geocodeUrl(prayerPanel.geocodeActiveQuery)
    geocodeProc.command = ["curl", "-fsS", "--max-time", "5", "--max-filesize", "65536", "-A", prayerPanel.geocoderUserAgent, url]
    geocodeProc.running = true
  }

  function selectSuggestion(idx) {
    if (!prayerPanel.h) return
    var choices = prayerPanel.locationSuggestions || []
    if (choices.length === 0) return
    var index = idx !== undefined ? idx : prayerPanel.suggestionIndex
    if (index < 0 || index >= choices.length) index = 0
    var chosen = choices[index]
    if (!chosen) return
    prayerPanel.h.saveLocation(chosen)
    prayerPanel.cancelEditingLocation()
  }

  onOpenedChanged: {
    if (opened) {
      prayerPanel.cursorIndex = -1
      prayerPanel.editingLocation = false
      prayerPanel.locationSuggestions = []
      if (prayerPanel.h) prayerPanel.h.now = new Date()
      Qt.callLater(function() {
        if (keyboardPanel.loadedContent) keyboardPanel.loadedContent.forceActiveFocus()
      })
    } else {
      geocodeDebounce.stop()
      prayerPanel.editingLocation = false
      prayerPanel.locationSuggestions = []
    }
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        prayerPanel.locationSuggestions = prayerPanel.editingLocation ? Model.parseGeocodingResults(text) : []
        prayerPanel.suggestionIndex = 0
        if (prayerPanel.editingLocation && prayerPanel.geocodePendingQuery !== prayerPanel.geocodeActiveQuery) {
          Qt.callLater(prayerPanel.startGeocode)
        }
      }
    }
  }

  Timer {
    id: geocodeDebounce
    interval: 250
    repeat: false
    onTriggered: prayerPanel.requestGeocode()
  }

  KeyboardPanel {
    id: keyboardPanel
    anchorItem: prayerPanel.anchorItem
    bar: prayerPanel.bar
    owner: prayerPanel.hostWidget || prayerPanel
    open: prayerPanel.opened
    focusTarget: keyboardPanel.loadedContent
    contentWidth: keyboardPanel.fittedContentWidth(Style.space(340))
    contentHeight: keyboardPanel.fittedContentHeight(keyboardPanel.loadedContentHeight, Style.space(560))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias locationField: locationField
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      blocked: prayerPanel.editingLocation

      onMoveRequested: function(dx, dy) {
        prayerPanel.moveCursor(dy)
      }
      onActivateRequested: prayerPanel.activateCursor()
      onCloseRequested: prayerPanel.close()
      onTabRequested: function(direction) {
        prayerPanel.switchPanel(direction)
      }
      onTextKey: function(t) {
        if ((t === "r" || t === "R") && prayerPanel.h) {
          prayerPanel.h.refresh()
        } else if (t === "l" || t === "L") {
          prayerPanel.startEditingLocation()
        }
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(12)

        PanelHero {
          id: hero
          width: parent.width
          foreground: prayerPanel.foreground
          fontFamily: prayerPanel.fontFamily
          title: (prayerPanel.h && prayerPanel.h.nextKey !== "")
            ? strings.t("prayer." + prayerPanel.h.nextKey)
            : strings.t("title")
          meta: {
            if (!prayerPanel.h) return ""
            if (prayerPanel.h.nextKey !== "" && prayerPanel.h.barTimeText !== "") {
              if (prayerPanel.h.countdownText !== "") {
                return strings.t("hero.meta").arg(prayerPanel.h.barTimeText).arg(prayerPanel.h.countdownText)
              }
              return prayerPanel.h.barTimeText
            }
            if (prayerPanel.h.effectiveErrorText !== "") return prayerPanel.h.effectiveErrorText
            if (prayerPanel.h.loading) return strings.t("loading")
            return prayerPanel.h.metaLine
          }
          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: "\u{F1827}"
              color: (prayerPanel.h && prayerPanel.h.soon) ? prayerPanel.accent : prayerPanel.foreground
              font.family: prayerPanel.fontFamily
              font.pixelSize: Style.font.display
            }
          }
          trailingControl: Component {
            BorderSurface {
              id: locationChip
              visible: prayerPanel.h !== null && prayerPanel.h.location !== null
              implicitWidth: chipRow.implicitWidth + Style.space(14)
              implicitHeight: chipRow.implicitHeight + Style.space(8)
              radius: Style.cornerRadius
              color: chipHover.hovered
                ? Style.hoverFillFor(hero.foreground, Commons.Color.accent)
                : "transparent"
              borderSpec: Border.controlSpec(chipHover.hovered ? "hover-cursor" : "normal", hero.foreground, Commons.Color.accent)

              Row {
                id: chipRow
                anchors.centerIn: parent
                spacing: Style.space(4)

                Text {
                  textFormat: Text.PlainText
                  text: "\u{F034E}"
                  color: hero.dim
                  font.family: hero.fontFamily
                  font.pixelSize: Style.font.caption
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  textFormat: Text.PlainText
                  text: (prayerPanel.h && prayerPanel.h.location) ? prayerPanel.h.location.name : ""
                  color: hero.foreground
                  font.family: hero.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              HoverHandler { id: chipHover }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (prayerPanel.editingLocation) prayerPanel.cancelEditingLocation()
                  else prayerPanel.startEditingLocation()
                }
              }

              PanelToolTip {
                visible: chipHover.hovered
                text: strings.t("location.change")
                fontFamily: hero.fontFamily
              }
            }
          }
        }

        // Inline city & country search
        Column {
          visible: prayerPanel.editingLocation
          width: parent.width
          spacing: Style.space(6)

          TextField {
            id: locationField
            width: parent.width
            trailingPadding: cancelLocationBtn.width + Style.space(8)
            placeholderText: strings.t("location.search")
            foreground: prayerPanel.foreground
            font.family: prayerPanel.fontFamily

            onTextChanged: if (prayerPanel.editingLocation) geocodeDebounce.restart()

            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                prayerPanel.cancelEditingLocation()
                event.accepted = true
              } else if (event.key === Qt.Key_Down) {
                if (prayerPanel.suggestionIndex < prayerPanel.locationSuggestions.length - 1) {
                  prayerPanel.suggestionIndex++
                }
                event.accepted = true
              } else if (event.key === Qt.Key_Up) {
                if (prayerPanel.suggestionIndex > 0) {
                  prayerPanel.suggestionIndex--
                }
                event.accepted = true
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                prayerPanel.selectSuggestion(prayerPanel.suggestionIndex)
                event.accepted = true
              }
            }

            PanelActionButton {
              id: cancelLocationBtn
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              iconText: "✕"
              fontSize: Style.font.bodySmall
              tooltipText: strings.t("location.cancel")
              foreground: prayerPanel.foreground
              fontFamily: prayerPanel.fontFamily
              onClicked: prayerPanel.cancelEditingLocation()
            }
          }

          Column {
            visible: prayerPanel.locationSuggestions.length > 0
            width: parent.width
            spacing: Style.space(2)

            Repeater {
              model: prayerPanel.locationSuggestions

              delegate: CursorSurface {
                required property var modelData
                required property int index
                width: parent.width
                implicitHeight: sugRow.implicitHeight + Style.spacing.rowPaddingX
                hasCursor: index === prayerPanel.suggestionIndex
                foreground: prayerPanel.foreground
                accent: prayerPanel.accent

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: prayerPanel.suggestionIndex = index
                  onClicked: prayerPanel.selectSuggestion(index)
                }

                RowLayout {
                  id: sugRow
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(10)
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: modelData.name
                    color: prayerPanel.foreground
                    font.family: prayerPanel.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }

                  Text {
                    Layout.fillWidth: true
                    visible: modelData.description !== ""
                    textFormat: Text.PlainText
                    text: modelData.description
                    color: prayerPanel.dim
                    font.family: prayerPanel.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }
                }
              }
            }
          }
        }

        Column {
          visible: prayerPanel.h !== null && prayerPanel.h.today !== null && prayerPanel.h.nextKey !== ""
          width: parent.width
          spacing: Style.space(6)

          Rectangle {
            width: parent.width
            height: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
            radius: height / 2
            color: Qt.alpha(prayerPanel.foreground, 0.15)

            Rectangle {
              width: Math.max(parent.height, parent.width * (prayerPanel.h ? prayerPanel.h.progress : 0))
              height: parent.height
              radius: height / 2
              color: (prayerPanel.h && prayerPanel.h.soon) ? prayerPanel.accent : prayerPanel.foreground

              Behavior on width {
                NumberAnimation {
                  duration: Style.duration(160)
                  easing.type: Easing.Bezier
                  easing.bezierCurve: Style.easeOut
                }
              }
            }
          }

          Item {
            width: parent.width
            implicitHeight: Math.max(prevCaption.implicitHeight, nextCaption.implicitHeight)

            Text {
              id: prevCaption
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: (prayerPanel.h && prayerPanel.h.prevKey !== "")
                ? strings.t("prayer." + prayerPanel.h.prevKey)
                : ""
              color: prayerPanel.dim
              font.family: prayerPanel.fontFamily
              font.pixelSize: Style.font.caption
            }

            Text {
              id: nextCaption
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: (prayerPanel.h && prayerPanel.h.nextKey !== "")
                ? strings.t("prayer." + prayerPanel.h.nextKey)
                : ""
              color: prayerPanel.dim
              font.family: prayerPanel.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        PanelSeparator {
          visible: prayerPanel.h !== null && prayerPanel.h.today !== null
          foreground: prayerPanel.foreground
        }

        Column {
          visible: prayerPanel.h !== null && prayerPanel.h.today !== null
          width: parent.width
          spacing: Style.space(8)

          PanelSectionHeader {
            width: parent.width
            text: (prayerPanel.h && prayerPanel.h.hijriLine !== "")
              ? strings.t("section.today").arg(prayerPanel.h.hijriLine)
              : strings.t("section.today.plain")
            foreground: prayerPanel.foreground
            fontFamily: prayerPanel.fontFamily
          }

          Column {
            id: rowsColumn
            width: parent.width
            spacing: Style.space(4)

            Repeater {
              model: Model.DISPLAY_KEYS

              delegate: CursorSurface {
                id: rowSurface
                required property string modelData
                readonly property int notifyIdx: Model.NOTIFY_KEYS.indexOf(modelData)
                readonly property bool isNotifiable: notifyIdx >= 0
                readonly property bool isNext: prayerPanel.h !== null && prayerPanel.h.nextKey === modelData
                readonly property bool notifyOn: isNotifiable && prayerPanel.h !== null && prayerPanel.h.isNotifyEnabled(modelData)
                readonly property string rawTime: (prayerPanel.h && prayerPanel.h.today) ? (prayerPanel.h.today[modelData] || "") : ""

                width: rowsColumn.width
                implicitHeight: rowLayout.implicitHeight + Style.spacing.rowPaddingX
                hasCursor: isNotifiable && !prayerPanel.editingLocation && prayerPanel.cursorIndex === notifyIdx
                current: isNext
                foreground: prayerPanel.foreground
                accent: prayerPanel.accent
                opacity: isNotifiable ? 1.0 : 0.6

                MouseArea {
                  anchors.fill: parent
                  visible: rowSurface.isNotifiable
                  enabled: rowSurface.isNotifiable
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: if (!prayerPanel.editingLocation) prayerPanel.cursorIndex = rowSurface.notifyIdx
                  onExited: if (prayerPanel.cursorIndex === rowSurface.notifyIdx) prayerPanel.cursorIndex = -1
                  onClicked: if (prayerPanel.h) prayerPanel.h.toggleNotify(rowSurface.modelData)
                }

                RowLayout {
                  id: rowLayout
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(10)
                  spacing: Style.space(8)

                  ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(1)

                    Text {
                      Layout.fillWidth: true
                      textFormat: Text.PlainText
                      text: strings.t("prayer." + rowSurface.modelData)
                      color: prayerPanel.foreground
                      font.family: prayerPanel.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: rowSurface.isNext
                      elide: Text.ElideRight
                    }

                    Text {
                      Layout.fillWidth: true
                      visible: rowSurface.isNext && prayerPanel.h !== null && prayerPanel.h.countdownText !== ""
                      textFormat: Text.PlainText
                      text: prayerPanel.h ? prayerPanel.h.countdownText : ""
                      color: prayerPanel.dim
                      font.family: prayerPanel.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: prayerPanel.h ? prayerPanel.h.formatClockString(rowSurface.rawTime) : ""
                    color: prayerPanel.foreground
                    font.family: prayerPanel.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: rowSurface.isNext
                    Layout.alignment: Qt.AlignVCenter
                  }

                  Item {
                    Layout.preferredWidth: Style.space(22)
                    Layout.preferredHeight: Style.space(22)
                    Layout.alignment: Qt.AlignVCenter

                    Text {
                      visible: rowSurface.isNotifiable
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: rowSurface.notifyOn ? "\u{F009A}" : "\u{F009B}"
                      color: prayerPanel.foreground
                      opacity: rowSurface.notifyOn ? 0.9 : 0.35
                      font.family: prayerPanel.fontFamily
                      font.pixelSize: Style.font.icon

                      Behavior on opacity {
                        NumberAnimation {
                          duration: Style.duration(140)
                          easing.type: Easing.OutCubic
                        }
                      }
                    }

                    HoverHandler {
                      id: bellHover
                      enabled: rowSurface.isNotifiable
                    }

                    PanelToolTip {
                      visible: rowSurface.isNotifiable && bellHover.hovered
                      text: rowSurface.notifyOn ? strings.t("notify.on") : strings.t("notify.off")
                      fontFamily: prayerPanel.fontFamily
                    }
                  }
                }
              }
            }
          }
        }

        Text {
          visible: prayerPanel.h !== null && prayerPanel.h.today !== null && prayerPanel.h.effectiveErrorText !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: prayerPanel.h ? prayerPanel.h.effectiveErrorText : ""
          color: prayerPanel.urgent
          font.family: prayerPanel.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Text {
          visible: prayerPanel.h !== null && prayerPanel.h.today !== null
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("hint")
          color: prayerPanel.dim
          font.family: prayerPanel.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
