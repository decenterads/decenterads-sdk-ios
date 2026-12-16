import Foundation

/// MRAID 2.0 bridge injected into every creative before its own scripts run.
/// Not supported, reported through the MRAID `error` event: resize, two-part expand, storePicture, createCalendarEvent.
enum MRAID {
    static let handlerName = "ownsdk"

    static func script(placementType: String) -> String {
        source.replacingOccurrences(of: "__PLACEMENT__", with: placementType)
    }

    private static let source = #"""
    (function () {
      if (window.mraid) return;
      var listeners = {}, state = 'loading', viewable = false, placement = '__PLACEMENT__';
      var expandProps = { width: 0, height: 0, useCustomClose: false, isModal: true };
      var resizeProps = {}, orientationProps = { allowOrientationChange: true, forceOrientation: 'none' };
      var maxSize = { width: 0, height: 0 }, screenSize = { width: 0, height: 0 };
      var position = { x: 0, y: 0, width: 0, height: 0 }, defaultPosition = position;

      function post(cmd, url) {
        window.webkit.messageHandlers.\#(handlerName).postMessage({ cmd: cmd, url: url || '' });
      }
      function fire(name) {
        var args = [].slice.call(arguments, 1);
        (listeners[name] || []).slice().forEach(function (fn) {
          try { fn.apply(null, args); } catch (e) { console.error(e); }
        });
      }
      function unsupported(action) {
        fire('error', action + ' is not supported', action);
      }
      function copy(obj) {
        return JSON.parse(JSON.stringify(obj));
      }

      window.mraid = {
        getVersion: function () { return '2.0'; },
        getState: function () { return state; },
        getPlacementType: function () { return placement; },
        isViewable: function () { return viewable; },
        addEventListener: function (name, fn) {
          (listeners[name] = listeners[name] || []).push(fn);
        },
        removeEventListener: function (name, fn) {
          if (!listeners[name]) return;
          listeners[name] = fn ? listeners[name].filter(function (item) { return item !== fn; }) : [];
        },
        open: function (url) { post('open', url); },
        close: function () { post('close'); },
        expand: function (url) {
          if (url) return unsupported('expand');
          post('expand');
        },
        useCustomClose: function () {},
        resize: function () { unsupported('resize'); },
        storePicture: function () { unsupported('storePicture'); },
        createCalendarEvent: function () { unsupported('createCalendarEvent'); },
        playVideo: function (url) { post('open', url); },
        supports: function (feature) { return feature === 'inlineVideo'; },
        getExpandProperties: function () { return copy(expandProps); },
        setExpandProperties: function (props) { for (var key in props) expandProps[key] = props[key]; },
        getResizeProperties: function () { return copy(resizeProps); },
        setResizeProperties: function (props) { resizeProps = props; },
        getOrientationProperties: function () { return copy(orientationProps); },
        setOrientationProperties: function (props) { for (var key in props) orientationProps[key] = props[key]; },
        getCurrentPosition: function () { return copy(position); },
        getDefaultPosition: function () { return copy(defaultPosition); },
        getMaxSize: function () { return copy(maxSize); },
        getScreenSize: function () { return copy(screenSize); },

        _update: function (info) {
          var sizeChanged = position.width !== info.position.width || position.height !== info.position.height;
          position = info.position;
          maxSize = info.maxSize;
          screenSize = info.screenSize;
          if (state === 'loading') {
            defaultPosition = position;
            expandProps.width = maxSize.width;
            expandProps.height = maxSize.height;
          } else if (sizeChanged) {
            fire('sizeChange', position.width, position.height);
          }
        },
        _setState: function (next) {
          var first = state === 'loading';
          state = next;
          if (first) fire('ready');
          fire('stateChange', state);
        },
        _setViewable: function (next) {
          if (viewable === next) return;
          viewable = next;
          fire('viewableChange', viewable);
        }
      };
    })();
    """#
}
