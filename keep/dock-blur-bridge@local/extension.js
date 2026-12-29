import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension, InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';

const BMS = 'blur-my-shell@aunetx';
const D2D = 'dash2dock-lite@icedman.github.com';
// Preset from Blur my Shell; the dock's own background colour is drawn on top of it.
const PIPELINE = 'pipeline_backdrop';
// Distance of the running dot below the icon, as a multiple of the dock's own hard-coded one.
const DOT_GAP = 1.8;
// GNOME's touchscreen swipes accept exactly 3 fingers; allow 3 to this many. Touchpad swipes already allow more.
const MAX_FINGERS = 5;
// Windows where a one-finger drag up or down on the touchscreen turns the scroll wheel.
const TOUCH_SCROLL_APPS = ['org.gnome.Ptyxis', 'org.gnome.ptyxis', 'gnome-terminal-server', 'org.gnome.Terminal'];
// Scroll units sent per pixel the finger moves.
const TOUCH_SCROLL_RATE = 0.1;
// Pixels a finger moves before it counts as a drag, and how long until it counts as a hold instead.
const DRAG_START = 12;
const HOLD_MS = 600;
// A finger not heard from for this long is taken to have lifted.
const FINGER_LOST_MS = 700;
// Leave the title bar alone, so tabs, buttons and moving the window work as usual.
const TITLE_BAR = 48;
// How much speed the glide keeps per millisecond after the finger lifts.
const GLIDE_KEEP = 0.997;

export default class DockBlurBridge extends Extension {
    enable() {
        this._enabled = true;
        this._blurs = new Map();
        this._injections = new InjectionManager();
        this._hooked = null;
        this._dotInjections = new InjectionManager();
        this._dotsPatched = false;
        this._patchDots();
        this._addTouch();
        this._allowMoreFingers();
        this._addTerminalScroll();
        Main.extensionManager.connectObject(
            'extension-state-changed', (_, ext) => this._onStateChanged(ext),
            'extensions-loaded', () => this._sync(), this);
        Main.uiGroup.connectObject('child-added', () => this._sync(), this);
        this._sync();
    }

    disable() {
        this._enabled = false;
        global.stage.disconnectObject(this);
        this._stopGlide();
        this._dropFinger();
        this._wheel = null;
        this._pans?.forEach(([pan, max]) => (pan.max_n_points = max));
        this._pans = null;
        this._dotInjections.clear();
        this._dotInjections = null;
        Main.extensionManager.disconnectObject(this);
        Main.uiGroup.disconnectObject(this);
        this._detachAll();
        this._injections.clear();
        this._injections = null;
        this._hooked = null;
        this._blurs = null;
    }

    _onStateChanged(ext) {
        if (ext.uuid !== BMS && ext.uuid !== D2D)
            return;
        this._patchDots();
        // drop our actors before Blur my Shell tears down what they depend on
        if (Main.extensionManager.lookup(BMS)?.state !== 1)
            this._detachAll();
        this._sync();
    }

    /// The dock's apps button and its own icons (such as the trash) only listen for mouse presses.
    /// Do the same thing on a tap. App icons are ordinary buttons and already handle touch.
    _addTouch() {
        global.stage.connectObject('captured-event::touch', (_, event) => {
            if (event.type() !== Clutter.EventType.TOUCH_BEGIN)
                return Clutter.EVENT_PROPAGATE;
            try {
                return this._onTap(global.stage.get_event_actor(event));
            } catch (e) {
                console.error(`[Dock Blur Bridge] ${e}\n${e.stack}`);
                return Clutter.EVENT_PROPAGATE;
            }
        }, this);
    }

    _onTap(target) {
        let item = null;
        for (let a = target; a; a = a.get_parent()) {
            if (a._background?.name === 'd2daBackground') {
                if (!item && a.dash?._showAppsIcon?.contains(target)) {
                    if (Main.overview.visible)
                        Main.overview.toggle();
                    else
                        Main.overview.showApps();
                    return Clutter.EVENT_STOP;
                }
                if (item) {
                    item._onClick();
                    return Clutter.EVENT_STOP;
                }
                break;
            }
            if (!item && a.custom_icon && typeof a._onClick === 'function')
                item = a;
        }
        return Clutter.EVENT_PROPAGATE;
    }

    /// Switch desktops (sideways) and open the overview (up) with 3, 4 or 5 fingers on the touchscreen.
    _allowMoreFingers() {
        this._pans = [Main.wm._workspaceAnimation?._swipeTracker, Main.overview._swipeTracker]
            .map(t => t?._panGesture)
            .filter(pan => pan?.min_n_points === 3)
            .map(pan => [pan, pan.max_n_points]);
        this._pans.forEach(([pan]) => (pan.max_n_points = MAX_FINGERS));
        if (this._pans.length < 2)
            console.warn('[Dock Blur Bridge] GNOME changed its swipe code; some 5-finger swipes are off');
    }

    /// Terminals, and full-screen programs in them such as Claude Code, only scroll by wheel.
    /// So act as a mouse when one finger drags there: up or down scrolls, sideways selects text.
    /// Taps and holds are left to the terminal, which already handles them.
    _addTerminalScroll() {
        const seat = global.stage.context.get_backend().get_default_seat();
        this._wheel = seat.create_virtual_device(Clutter.InputDeviceType.POINTER_DEVICE);
        this._fingers = new Map();
        this._finger = null;
        global.stage.connectObject('captured-event::touch', (_, event) => {
            try {
                return this._onTerminalTouch(event);
            } catch (e) {
                this._dropFinger();
                console.error(`[Dock Blur Bridge] ${e}\n${e.stack}`);
                return Clutter.EVENT_PROPAGATE;
            }
        }, this);
    }

    _onTerminalTouch(event) {
        const type = event.type(), slot = event.get_event_sequence().get_slot(), [x, y] = event.get_coords();
        const now = GLib.get_monotonic_time() / 1000;
        if (type === Clutter.EventType.TOUCH_BEGIN) {
            const gliding = !!this._glideId;
            this._stopGlide();
            // while the overview or a menu is open, lifted fingers are not reported here, so forget old ones
            for (const [s, seen] of this._fingers) {
                if (now - seen > FINGER_LOST_MS)
                    this._fingers.delete(s);
            }
            this._fingers.set(slot, now);
            // more fingers: leave it to the desktop's own swipes
            if (this._fingers.size > 1) {
                this._dropFinger();
                return Clutter.EVENT_PROPAGATE;
            }
            if (Main.actionMode !== Shell.ActionMode.NORMAL || !this._isTerminalAt(x, y))
                return Clutter.EVENT_PROPAGATE;
            this._finger = {slot, x0: x, y0: y, y, start: now, mode: gliding ? 'done' : 'wait', track: [[now, y]]};
            // this touch only stops the glide, so the app should not act on it
            if (gliding)
                this._takeFromApp();
            return Clutter.EVENT_PROPAGATE;
        }

        const ended = type === Clutter.EventType.TOUCH_END || type === Clutter.EventType.TOUCH_CANCEL;
        if (ended)
            this._fingers.delete(slot);
        else if (this._fingers.has(slot))
            this._fingers.set(slot, now);
        const f = this._finger;
        if (!f || f.slot !== slot)
            return Clutter.EVENT_PROPAGATE;
        if (type === Clutter.EventType.TOUCH_CANCEL) {
            this._dropFinger();
            return Clutter.EVENT_STOP;
        }
        if (type === Clutter.EventType.TOUCH_UPDATE) {
            const dx = Math.abs(x - f.x0), dy = Math.abs(y - f.y0);
            if (f.mode === 'wait' && Math.max(dx, dy) >= DRAG_START) {
                if (now - f.start > HOLD_MS) {
                    f.mode = 'done';
                } else {
                    this._takeFromApp();
                    f.mode = dy >= dx ? 'scroll' : 'select';
                    if (f.mode === 'select')
                        this._press(x, y, Clutter.BUTTON_PRIMARY, true);
                }
            }
            if (f.mode === 'scroll') {
                // every touch takes the pointer off the window, and the first event after that is lost
                this._movePointer(f.x0, f.y0);
                this._turnWheel(f.y - y);
                f.y = y;
                f.track.push([now, y]);
                while (f.track.length > 2 && now - f.track[0][0] > 100)
                    f.track.shift();
            } else if (f.mode === 'select') {
                this._movePointer(x, y);
            }
            return Clutter.EVENT_STOP;
        }
        // finger lifted
        const mode = f.mode, [t0, y0] = f.track[0], idle = now - f.track.at(-1)[0];
        if (mode === 'scroll') {
            f.mode = 'done';
            const ms = f.track.at(-1)[0] - t0;
            this._glide(idle < 60 && ms > 0 ? (y0 - f.track.at(-1)[1]) / ms : 0);
        }
        this._dropFinger();
        return Clutter.EVENT_STOP;
    }

    /// Taking all input for an instant makes the desktop cancel the touch for the app.
    _takeFromApp() {
        global.stage.grab(global.stage).dismiss();
    }

    /// Forget the finger, letting go of anything it was doing.
    _dropFinger() {
        const f = this._finger;
        this._finger = null;
        if (f?.mode === 'select')
            this._wheel.notify_button(GLib.get_monotonic_time(), Clutter.BUTTON_PRIMARY, Clutter.ButtonState.RELEASED);
        else if (f?.mode === 'scroll')
            this._endWheel();
    }

    _movePointer(x, y) {
        this._wheel.notify_absolute_motion(GLib.get_monotonic_time(), x, y);
    }

    _press(x, y, button, down) {
        this._movePointer(x, y);
        this._wheel.notify_button(GLib.get_monotonic_time(), button,
            down ? Clutter.ButtonState.PRESSED : Clutter.ButtonState.RELEASED);
    }

    _isTerminalAt(x, y) {
        for (let a = global.stage.get_actor_at_pos(Clutter.PickMode.REACTIVE, x, y); a; a = a.get_parent()) {
            if (a.meta_window) {
                return TOUCH_SCROLL_APPS.includes(a.meta_window.get_wm_class()) &&
                    y > a.meta_window.get_frame_rect().y + TITLE_BAR;
            }
        }
        return false;
    }

    _turnWheel(pixels) {
        this._wheel?.notify_scroll_continuous(GLib.get_monotonic_time(), 0, pixels * TOUCH_SCROLL_RATE,
            Clutter.ScrollSource.CONTINUOUS, Clutter.ScrollFinishFlags.NONE);
    }

    _endWheel() {
        this._wheel?.notify_scroll_continuous(GLib.get_monotonic_time(), 0, 0,
            Clutter.ScrollSource.CONTINUOUS, Clutter.ScrollFinishFlags.VERTICAL);
    }

    /// Keep scrolling after the finger lifts, slowing down. Speed is in pixels per millisecond.
    _glide(speed) {
        let last = GLib.get_monotonic_time();
        this._glideId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 16, () => {
            const now = GLib.get_monotonic_time();
            const ms = (now - last) / 1000;
            last = now;
            speed *= GLIDE_KEEP ** ms;
            if (Math.abs(speed) < 0.05) {
                this._glideId = 0;
                this._endWheel();
                return GLib.SOURCE_REMOVE;
            }
            this._turnWheel(speed * ms);
            return GLib.SOURCE_CONTINUE;
        });
    }

    _stopGlide() {
        if (this._glideId) {
            GLib.source_remove(this._glideId);
            this._glideId = 0;
            this._endWheel();
        }
    }

    /// Widen the gap between dock icons and their running dot.
    async _patchDots() {
        try {
            const d2d = Main.extensionManager.lookup(D2D);
            if (this._dotsPatched || d2d?.state !== 1)
                return;
            const {DockItemDotsOverlay} = await import(d2d.dir.get_child('dockItems.js').get_uri());
            if (!this._enabled || this._dotsPatched)
                return;
            this._dotsPatched = true;
            this._dotInjections.overrideMethod(DockItemDotsOverlay.prototype, 'update', original => function (...args) {
                original.apply(this, args);
                this.renderer.translationX *= DOT_GAP;
                this.renderer.translationY *= DOT_GAP;
            });
        } catch (e) {
            console.error(`[Dock Blur Bridge] ${e}\n${e.stack}`);
        }
    }

    async _sync() {
        try {
            const bms = Main.extensionManager.lookup(BMS);
            if (bms?.state !== 1 || !global.blur_my_shell)
                return;
            const {StaticBlur} = await import(
                bms.dir.resolve_relative_path('render/static_blur/static_blur.js').get_uri());
            if (!this._enabled || bms.state !== 1 || !global.blur_my_shell?._shared_backgrounds)
                return;
            this._hookDisable(bms.stateObj);
            for (const actor of Main.uiGroup.get_children()) {
                if (actor._background?.name === 'd2daBackground' && !this._blurs.has(actor))
                    this._attach(actor, StaticBlur);
            }
        } catch (e) {
            console.error(`[Dock Blur Bridge] ${e}\n${e.stack}`);
        }
    }

    /// The blurs need Blur my Shell to be destroyed, so they must go before it is torn down.
    _hookDisable(stateObj) {
        if (this._hooked === stateObj)
            return;
        this._injections.clear();
        this._hooked = stateObj;
        const bridge = this;
        this._injections.overrideMethod(stateObj, 'disable', original => function () {
            bridge._detachAll();
            return original.call(this);
        });
    }

    _attach(dock, StaticBlur) {
        const monitor = Main.layoutManager.findMonitorForActor(dock) ?? Main.layoutManager.primaryMonitor;
        if (!monitor)
            return;
        const bg = dock._background;
        const radius = () => {
            const scale = St.ThemeContext.get_for_stage(global.stage).scale_factor;
            return bg.get_stage() ? bg.get_theme_node().get_border_radius(St.Corner.TOPLEFT) / scale : 0;
        };
        const blur = new StaticBlur({
            name: 'dock-blur-bridge',
            monitorIndex: monitor.index,
            pipelineId: PIPELINE,
            getRadius: radius,
        });
        dock.insert_child_at_index(blur, 0);

        const update = () => {
            const m = Main.layoutManager.monitors[blur.monitorIndex];
            if (!m)
                return;
            const dx = dock.x + dock.translation_x - m.x;
            const dy = dock.y + dock.translation_y - m.y;
            // translation, unlike position, does not relayout the dock on every animation frame
            blur.set_translation(-dx, -dy, 0);
            blur.set_clip(bg.x + dx, bg.y + dy, Math.max(bg.width, 0), Math.max(bg.height, 0));
            blur.visible = bg.visible && bg.width > 0 && (dock.extension?.blur_background ?? true);
            blur.opacity = bg.opacity;
        };
        for (const s of ['x', 'y', 'width', 'height', 'opacity', 'visible'])
            bg.connectObject(`notify::${s}`, update, blur);
        bg.connectObject('style-changed', () => blur.updateCorners(), blur);
        for (const s of ['x', 'y', 'translation-x', 'translation-y'])
            dock.connectObject(`notify::${s}`, update, blur);
        blur.connect('destroy', () => this._blurs?.delete(dock));
        this._blurs.set(dock, blur);
        update();
    }

    _detachAll() {
        for (const blur of [...this._blurs?.values() ?? []])
            blur.destroy();
        this._blurs?.clear();
    }
}
