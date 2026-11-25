import std/[math]
import pkg/sigui/[uibase, mouseArea, animations]
import ./[colors, fonts, transitions, icons]

type
  MenuEntry* = ref object of MouseArea
    ## a single row of a Menu.
    ## click is taken as `clicked` only while `enabled`
    text*: Property[string]
    shortcut*: Property[string]
      ## hint displayed on the right (e.g. "Ctrl+O"),
      ## registering the actual keybinding is up to the application
    checkable*: Property[bool]
    checked*: Property[bool]
    enabled*: Property[bool] = true.property

    menu*: Menu
      ## the menu this entry is a row of

    contentW: Property[float32]
      ## width needed to fit the entry, the menu is as wide as the widest one

  MenuSeparator* = ref object of Uiobj
    ## a thin line between groups of entries of a Menu

  Menu* = ref object of Uiobj
    ## a vertical list of MenuEntry and MenuSeparator (its childs), a dropdown menu.
    ## composed inside a MenuButton, or used on its own
    opened*: Property[bool]
    ownerArea*: Uiobj
      ## clicks inside this object don't close the menu, e.g. the menubar of the menu

  MenuButton* = ref object of MouseArea
    ## a menubar button that opens its `menu`,
    ## the entries of the menu are composed inside the button
    text*: Property[string]
    opened*: Property[bool]
    menu*: Menu

  MenuBar* = ref object of Uiobj
    ## horizontal menubar: a row of MenuButtons with dropdown menus,
    ## only one menu is opened at a time.
    ## Its childs are MenuButtons, `openedIndex` is the index of a button among them
    openedIndex*: Property[int] = (-1).property
      ## index of the menu that is currently opened, -1 = closed

    syncing: bool

registerComponent MenuEntry
registerComponent MenuSeparator
registerComponent Menu
registerComponent MenuButton
registerComponent MenuBar


const menuFontSize = 13'f32
const menuRowHeight = 26'f32
const menuPad = 6'f32
const menuCheckAreaWidth = 16'f32
const menuShortcutGap = 16'f32


proc pressedInside(obj: Uiobj): bool =
  ## whether the mouse was pressed inside `obj`
  let pos = obj.root.mouseState.pos - obj.globalXy
  pos.x in 0'f32..obj.w[] and pos.y in 0'f32..obj.h[]


proc isRow(obj: Uiobj): bool =
  obj of MenuEntry or obj of MenuSeparator


proc layoutRows(this: Menu, removed: Uiobj = nil) =
  ## rows go one under another, as wide as the menu, and the menu is as wide as the widest row.
  ## called when rows are added, removed or change their content
  var y = menuPad
  var w = 0'f32
  for row in this.childs:
    if row == removed or not row.isRow(): continue
    if row of MenuEntry:
      w = max(w, row.MenuEntry.contentW[])
    y += row.h[]

  this.w[] = w + menuPad * 2
  this.h[] = y + menuPad

  y = menuPad
  for row in this.childs:
    if row == removed or not row.isRow(): continue
    row.x[] = menuPad
    row.y[] = y
    row.w[] = w
    y += row.h[]


method init*(this: Menu) =
  procCall this.super.init()

  this.makeLayout:
    visibility = binding: (if this.opened[]: visible else: collapsed)

    on this.opened.changed:
      # while opened the menu must be above all other content
      if this.opened[]: this.layer = this.root.after
      else: this.layer = nil

    # close on escape always, on click outside of the menu and its owner area
    this.gotSignal.connectTo this, signal:
      if signal of WindowEvent and signal.WindowEvent.event of KeyEvent:
        let e = (ref KeyEvent)(signal.WindowEvent.event)
        if e.pressed and e.key == Key.escape:
          this.opened[] = false

      if signal of WindowEvent and signal.WindowEvent.event of MouseButtonEvent:
        let e = (ref MouseButtonEvent)(signal.WindowEvent.event)
        if e.pressed and not this.pressedInside() and
            (this.ownerArea == nil or not this.ownerArea.pressedInside()):
          this.opened[] = false

    on ChildAdded:
      if signal.child of MenuEntry:
        signal.child.MenuEntry.contentW.changed.connectTo this: this.layoutRows()
      this.layoutRows()

    on ChildRemoved:
      # the child is still among the childs here, so it is excluded by hand
      if signal.child of MenuEntry:
        disconnect(signal.child.MenuEntry.contentW.changed, this.eventHandler)
      this.layoutRows(signal.child)

    - MouseArea.new:  # background, takes the clicks that no row took, e.g. on a disabled entry
      this.fill(parent)

      - UiRect.new:
        this.fill(parent)
        radius = radius_default
        color = binding: color_bg_button[]

    # the rows don't reach the edges of the menu, so the border is drawn before them
    # (and not layered: a layered child is drawn even while the menu is collapsed)
    - UiRectBorder.new:
      this.fill(parent)
      radius = radius_default
      borderWidth = borderWidth_default
      color = binding: color_border_button[]

    this.layoutRows()


method init*(this: MenuEntry) =
  procCall this.super.init()

  doAssert this.parent of Menu, "MenuEntry must be composed inside a Menu"
  this.menu = this.parent.Menu

  this.makeLayout:
    h = menuRowHeight
    cursor = binding: (if this.enabled[]: pointingHand else: arrow)
      # a disabled entry doesn't take the click
    acceptedButtons = binding: (if this.enabled[]: {MouseButton.left} else: {})

    contentW = binding:
      let font = font_default.withSize(menuFontSize)
      var w = menuCheckAreaWidth + font.layoutBounds(this.text[]).x
      if this.shortcut[] != "":
        w += menuShortcutGap + font.layoutBounds(this.shortcut[]).x
      w

    on this.clicked:
      this.menu.opened[] = false

    - UiRect.new:  # hover highlight
      this.fill(parent)
      radius = radius_default - 1
      color = binding:
        if not parent.enabled[]: color_bg_button[]
        elif parent.pressed[]: color_bg_button_pressed[]
        elif parent.hovered[]: color_bg_button_hovered[]
        else: color_bg_button[]
      addTransition this.color

    --- UiSvgImage.new:  # check mark, only for checkable entries
      <--- {update}: this.checkable[]

      if not parent.checkable[]: break

      x = menuPad + 2
      centerY = parent.center
      w = 12
      h = 12
      image = "check".icon.svg
      color = binding:
        if not parent.enabled[]: color_fg_disabled[]
        elif parent.hovered[]: color_fg_active[]
        else: color_fg[]
      visibility = binding: (if parent.checked[]: visible else: collapsed)

    - UiText.new:
      x = menuPad + menuCheckAreaWidth
      centerY = parent.center

      font = font_default.withSize(menuFontSize)
      text = binding: parent.text[]
      color = binding:
        if not parent.enabled[]: color_fg_disabled[]
        elif parent.hovered[]: color_fg_active[]
        else: color_fg[]
      addTransition this.color

    --- UiText.new:  # shortcut hint, only when there is one
      <--- {update}: this.shortcut[]

      if parent.shortcut[] == "": break

      right = parent.right - menuPad
      centerY = parent.center

      font = font_default.withSize(menuFontSize)
      text = parent.shortcut[]
      color = binding:
        if not parent.enabled[]: color_fg_disabled[]
        elif parent.hovered[]: color_fg_active[]
        else: color_fg_placeholder[]


method init*(this: MenuSeparator) =
  procCall this.super.init()

  this.makeLayout:
    h = menuRowHeight / 2

    - UiRect.new:
      x = menuPad
      centerY = parent.center
      w = binding: parent.w[] - menuPad * 2
      h = 1
      color = binding: color_border_button[]


method init(this: MenuButton) =
  procCall this.super.init()

  this.makeLayout:
    this.fillVertical(parent)

    w = binding:
      let font = font_default.withSize(menuFontSize)
      2 * 7 + font.layoutBounds(root.text[]).x

    - UiRect.new:
      this.fill(parent)
      radius = radius_default - 1

      color = binding:
        if root.opened[]:
          if root.pressed[]: color_bg_accent_button_pressed[]
          elif root.hovered[]: color_bg_accent_button_hovered[]
          else: color_bg_accent_button[]
        else:
          if root.pressed[]: color_bg_menubar_pressed[]
          elif root.hovered[]: color_bg_menubar_hovered[]
          else: color_bg_menubar[]

      addTransition this.color

    - UiText.new:
      this.centerIn(parent)

      font = font_default.withSize(menuFontSize)
      text = binding: root.text[]
      color = binding:
        if root.opened[]: color_fg_accent[]
        elif root.hovered[] or root.pressed[]: color_fg_active[]
        else: color_fg[]

      addTransition this.color

    on this.clicked:
      root.menu.opened[] = not root.menu.opened[]

    opened = binding: root.menu.opened[]

    - Menu.new as root.menu:  # the dropdown
      x = 0
      y = binding: parent.h[]

  this.newChildsObject = this.menu


proc layoutButtons(this: MenuBar, removed: Uiobj = nil) =
  var x = 0'f32
  for child in this.childs:
    if child == removed: continue
    child.MenuButton.x[] = x
    x += child.MenuButton.w[]
  this.w[] = x


proc syncMenus(this: MenuBar) =
  ## only the menu `openedIndex` points to is opened
  if this.syncing: return
  this.syncing = true
  for i, child in this.childs:
    child.MenuButton.menu.opened[] = (i == this.openedIndex[])
  this.syncing = false


proc menuOpenedChanged(this: MenuBar, button: MenuButton) =
  ## `openedIndex` follows the menu that was opened or closed by a click
  if this.syncing: return
  if button.menu.opened[]:
    this.openedIndex[] = this.childs.find(button)
  elif this.openedIndex[] == this.childs.find(button):
    this.openedIndex[] = -1


proc updateOpenedIndex(this: MenuBar, removed: Uiobj = nil) =
  ## after buttons were added or removed
  ## `openedIndex` is the index of the opened menu, -1 when all are closed
  var index = -1
  for i, child in this.childs:
    if child != removed and child.MenuButton.menu.opened[]:
      index = i
  this.openedIndex[] = index


proc hoveredChanged(this: MenuBar, button: MenuButton) =
  ## hovering a button while a menu is opened switches to the menu of the button
  if button.hovered[] and this.openedIndex[] != -1:
    this.openedIndex[] = this.childs.find(button)


proc addButton(this: MenuBar, button: MenuButton) =
  button.menu.ownerArea = this
  button.w.changed.connectTo this: this.layoutButtons()
  button.menu.opened.changed.connectTo this: this.menuOpenedChanged(button)
  button.hovered.changed.connectTo this: this.hoveredChanged(button)
  this.layoutButtons()
  # the indices of the buttons could have changed
  this.updateOpenedIndex()


proc removeButton(this: MenuBar, button: MenuButton) =
  button.menu.opened[] = false
  disconnect(button.w.changed, this.eventHandler)
  disconnect(button.menu.opened.changed, this.eventHandler)
  disconnect(button.hovered.changed, this.eventHandler)
  this.layoutButtons(button)
  this.updateOpenedIndex(button)


method init*(this: MenuBar) =
  procCall this.super.init()

  this.h[] = 30

  this.makeLayout:
    on this.openedIndex.changed:
      this.syncMenus()

    on ChildAdded:
      if signal.child.parent == this:
        this.addButton(signal.child.MenuButton)

    on ChildRemoved:
      if signal.child.parent == this:
        this.removeButton(signal.child.MenuButton)
