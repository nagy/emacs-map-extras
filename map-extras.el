;;; map-extras.el --- More configuration for built-in map.el -*- lexical-binding: t -*-
;;
;; Copyright (C) 2025-2026 Daniel Nagy
;;
;; Author: Daniel Nagy <https://github.com/nagy>
;; Maintainer: Daniel Nagy <danielnagy@posteo.de>
;; Created: January 31, 2025
;; Version: 0.1
;; Homepage: https://github.com/nagy/emacs-map-extras
;; Package-Requires: ((emacs "31.1"))
;; SPDX-License-Identifier: AGPL-3.0-or-later
;;
;; This file is NOT part of GNU Emacs.
;;
;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU Affero General Public License as
;; published by the Free Software Foundation, either version 3 of the
;; License, or (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU Affero General Public License for more details.
;;
;; You should have received a copy of the GNU Affero General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.
;;
;;; Commentary:
;;
;;  More configuration for built-in map.el.
;;
;;  Teaches the map.el protocol to buffers, overlays, windows,
;;  processes, frames, threads, keymaps, char-tables, markers, `url'
;;  objects, `ts' timestamps, tree-sitter nodes and EIEIO objects, plus
;;  `map-extras-define-for-struct' and `map-extras-transformer'.
;;  Lookups default to `eq' for symbol and integer keys; char-table
;;  range keys are dispatched directly, and key-translating maps
;;  delegate to their inner map.  Pass TESTFN explicitly for anything
;;  else.
;;
;;; Code:

(require 'map)
(require 'eieio)

(defun map-extras--elt (key map default &optional testfn)
  "Look up KEY in MAP, returning DEFAULT when absent.
Keys are compared with TESTFN, defaulting to `eq'.

Unlike map.el, which picks the test function per map type (`equal'
for alists, `eq' for plists), this package always defaults to `eq':
most exposed keys are symbols or small integers, for which `eq' is
both correct and fast.  Char-table range keys are looked up
directly without comparison.  Pass an explicit TESTFN (typically
`equal') for exotic keys such as string overlay properties."
  (let ((match (or testfn #'eq)))
    (catch 'map-extras--found
      (map-do (lambda (k v)
                (when (funcall match k key)
                  (throw 'map-extras--found v)))
              map)
      default)))

;;; Supported operations

;; Writability and supported operations, per type:
;;
;; | type    | map-elt keys                     | map-put!            |
;; |---------+----------------------------------+---------------------|
;; | buffer  | name file-name point size window | name directory      |
;; |         | process narrowed directory       |                     |
;; |         | major-mode last-name             |                     |
;; | overlay | start end buffer properties      | structural keys;    |
;; |         |                                  | others = overlay-put|
;; | window  | buffer left right point          | cursor-type         |
;; |         | parameters start cursor-type    |                     |
;; | process | name id plist status buffer      | filter sentinel     |
;; |         | filter sentinel contact command  |                     |
;; |         | mark                             |                     |
;; | frame   | name title visible width height  | read-only           |
;; |         | selected id deletable use-time   |                     |
;; |         | initial                          |                     |
;; | thread  | name live buffer-disposition     | buffer-disposition  |
;; | keymap  | single events (shallow)          | define-key          |
;; | char-table | characters, (FROM . TO) ranges| characters and ranges |
;; | marker  | position buffer last-position    | read-only           |
;; | url     | type user password host portspec | all keys            |
;; |         | filename target attributes       |                     |
;; | ts      | year month day hour minute second| read-only           |
;; | treesit-node | type start end parent parser | read-only          |
;; |         | language named missing extra      |                     |
;; |         | has-error outdated live field-name|                     |
;; |         | index child-count                 |                     |
;; | EIEIO   | public bound slots               | public slots        |
;; | struct  | slots via macro                  | opt-in :writable    |
;;
;; `map-copy' and `map-delete' are intentionally unsupported for the
;; object types below: these objects are identities (copying a buffer
;; makes no sense) and their attributes are not deletable.  Use
;; `map-pairs' for an alist snapshot of the current state.

;;; Type definitions

(defmacro map-extras--define-map-type (type name plural keys &optional put note)
  "Define `map.el' methods for TYPE, with NAME and PLURAL for docs.
KEYS is a list of (KEY ACCESSOR) pairs where ACCESSOR is an
expression reading the value from `map'.  PUT is an optional list
of (KEY FORM) pairs for `map-put!'; FORM may use `map', `key' and
`value', and a KEY of `_' is the fallback clause.  Without PUT the
type is read-only and every write signals `user-error'.
NOTE, when non-nil, is appended to the `map-do' docstring."
  (declare (indent 3))
  `(progn
     (cl-defmethod mapp ((_map ,type))
       ,(format "%s always count as maps." plural))
     (cl-defmethod map-do (function (map ,type))
       ,(concat (format "Call FUNCTION on each key-value pair of the %s MAP."
                        name)
                (if note (concat "\n" note) ""))
       ,@(mapcar (lambda (entry)
                   `(funcall function ',(car entry) ,(cadr entry)))
                 keys))
     (cl-defmethod map-elt ((map ,type) key &optional default testfn)
       ,(concat "Return MAP's value for KEY (a "
                name
                "), or DEFAULT if absent."
                "\nWith TESTFN, scan the keys with that test.")
       (if testfn
           (map-extras--elt key map default testfn)
         (pcase key
           ,@(mapcar (lambda (entry)
                       `(',(car entry) ,(cadr entry)))
                     keys)
           (_ (map-extras--elt key map default)))))
     ,@(if put
           `((cl-defmethod map-put! ((map ,type) key value &optional _testfn)
               ,(format "Set MAP's KEY to VALUE (a %s)." name)
               (pcase key
                 ,@(mapcar (lambda (clause)
                             (if (eq (car clause) '_)
                                 (list '_ (cadr clause))
                               `(',(car clause) ,(cadr clause))))
                           put)
                 ,@(unless (assq '_ put)
                     `((_ (user-error "Cannot write key %S to %s"
                                      key ',type)))))))
         `((cl-defmethod map-put! ((_map ,type) key _value &optional _testfn)
             ,(concat (format "Set MAP's KEY to VALUE (a %s)." name)
                      (format "\n%s are read-only maps; every key signals"
                              plural)
                      " `user-error'.")
             (user-error "Cannot write key %S to %s" key ',type))))))

;;; Buffer

(map-extras--define-map-type buffer "buffer" "Buffers"
  ((name (buffer-name map))
   (file-name (buffer-file-name map))
   (point (with-current-buffer map (point)))
   (size (buffer-size map))
   (window (get-buffer-window map t))
   (process (get-buffer-process map))
   (narrowed (with-current-buffer map (buffer-narrowed-p)))
   (directory (buffer-local-value 'default-directory map))
   (major-mode (buffer-local-value 'major-mode map)))
  ((name (with-current-buffer map (rename-buffer value)))
   (directory (with-current-buffer map (cd value)))
   ;; Unknown keys would otherwise be silently dropped.
   (_ (user-error "Cannot write key %S to %s" key 'buffer)))
  "Only cheap keys here: `map-elt' and `map-keys' iterate this, so
expensive attributes (e.g. `buffer-hash') must not be computed on
every query.  Call `buffer-hash' directly when needed.")

(cl-defmethod map-do :around (function (map buffer))
  "Call FUNCTION on each key-value pair of the buffer MAP."
  (cl-call-next-method)
  (funcall function 'last-name (buffer-last-name map)))

(cl-defmethod map-elt :around ((map buffer) key &optional _default testfn)
  "Return MAP's value for KEY (a buffer), or DEFAULT if absent."
  (if (and (eq key 'last-name) (not testfn))
      (buffer-last-name map)
    (cl-call-next-method)))

;;; Overlay

(map-extras--define-map-type overlay "overlay" "Overlays"
  ((start (overlay-start map))
   (end (overlay-end map))
   (buffer (overlay-buffer map))
   (properties (overlay-properties map)))
  ((start (move-overlay map value (overlay-end map)))
   (end (move-overlay map (overlay-start map) value))
   (buffer (move-overlay map (overlay-start map) (overlay-end map) value))
   ;; Anything else is an overlay property, stored on the overlay itself.
   (_ (overlay-put map key value))))

;;; Window

(map-extras--define-map-type window "window" "Windows"
  ((buffer (window-buffer map))
   (left (window-left map))
   (right (window-right map))
   (point (window-point map))
   (parameters (window-parameters map))
   (start (window-start map)))
  nil
  "`window-end' may force redisplay, so it is deliberately excluded
from the iteration; call `window-end' directly when needed.")

(cl-defmethod map-do :around (function (map window))
  "Call FUNCTION on each key-value pair of the window MAP."
  (cl-call-next-method)
  (funcall function 'cursor-type (window-cursor-type map)))

(cl-defmethod map-elt :around ((map window) key &optional _default testfn)
  "Return MAP's value for KEY (a window), or DEFAULT if absent."
  (if (and (eq key 'cursor-type) (not testfn))
      (window-cursor-type map)
    (cl-call-next-method)))

(cl-defmethod map-put! :around ((map window) key value &optional _testfn)
  "Set MAP's KEY to VALUE (a window), or defer for unsupported keys."
  (if (eq key 'cursor-type)
      (set-window-cursor-type map value)
    (cl-call-next-method)))

;;; Process

(map-extras--define-map-type process "process" "Processes"
  ((name (process-name map))
   (id (process-id map))
   (plist (process-plist map))
   (status (process-status map))
   (buffer (process-buffer map))
   (filter (process-filter map))
   (sentinel (process-sentinel map))
   (contact (process-contact map))
   (command (process-command map))
   (mark (process-mark map)))
  ((filter (set-process-filter map value))
   (sentinel (set-process-sentinel map value))
   (_ (user-error "Cannot write key %S to %s" key 'process)))
  "`process-attributes' is a system call, deliberately excluded from
the iteration; call it directly when needed.")

;;; Frame

(map-extras--define-map-type frame "frame" "Frames"
  ((name (frame-parameter map 'name))
   (title (frame-parameter map 'title))
   (visible (frame-visible-p map))
   (width (frame-width map))
   (height (frame-height map))
   (selected (eq map (selected-frame))))
  nil
  "Cheap keys only: skip `frame-parameters', `frame-position',
`frame-monitor-attributes' and the *pixel-* geometries, which can
force a round-trip with the window system.")

(cl-defmethod map-do :around (function (map frame))
  "Call FUNCTION on each key-value pair of the frame MAP."
  (cl-call-next-method)
  (funcall function 'id (frame-id map))
  (funcall function 'deletable (frame-deletable-p map))
  (funcall function 'use-time (frame-use-time map))
  (funcall function 'initial (frame-initial-p map)))

(cl-defmethod map-elt :around ((map frame) key &optional _default testfn)
  "Return MAP's value for KEY (a frame), or DEFAULT if absent."
  (if testfn
      (cl-call-next-method)
    (pcase key
      ('id (frame-id map))
      ('deletable (frame-deletable-p map))
      ('use-time (frame-use-time map))
      ('initial (frame-initial-p map))
      (_ (cl-call-next-method)))))

;;; Thread

(map-extras--define-map-type thread "thread" "Threads"
  ((name (thread-name map))
   (live (thread-live-p map))))

(cl-defmethod map-do :around (function (map thread))
  "Call FUNCTION on each key-value pair of the thread MAP."
  (cl-call-next-method)
  (funcall function 'buffer-disposition
           (thread-buffer-disposition map)))

(cl-defmethod map-elt :around ((map thread) key &optional _default testfn)
  "Return MAP's value for KEY (a thread), or DEFAULT if absent."
  (if (and (eq key 'buffer-disposition) (not testfn))
      (thread-buffer-disposition map)
    (cl-call-next-method)))

(cl-defmethod map-put! :around ((map thread) key value &optional _testfn)
  "Set MAP's KEY to VALUE (a thread), or defer for unsupported keys."
  (if (eq key 'buffer-disposition)
      (thread-set-buffer-disposition map value)
    (cl-call-next-method)))

;;; Keymaps

;; A keymap is a list, so a separate type specializer cannot give it
;; its own dispatch tag without colliding with map.el's `list' tag.
;; Instead, wrap the list methods: keymaps are detected at runtime and
;; everything else falls through via `cl-call-next-method'.
;;
;; All keymap operations are SHALLOW: iteration yields prefix keys
;; bound to subkeymaps, `map-elt' looks up single events only, and
;; `map-put!' defines single-event bindings.  Use `map-nested-elt'
;; with a list of events for prefix paths, or `lookup-key' directly.

(cl-defmethod mapp :around ((map list))
  "Return t if LIST counts as a map; keymaps do, other lists defer."
  (or (keymapp map) (cl-call-next-method)))

(cl-defmethod map-do :around (function (map list))
  "Call FUNCTION on each event binding if MAP is a keymap; else defer.
Shallow iteration: prefix keys appear with a subkeymap binding."
  (if (keymapp map)
      (map-keymap (lambda (event binding)
                    (funcall function event binding))
                  map)
    (cl-call-next-method)))

(cl-defmethod map-elt :around ((map list) key &optional default testfn)
  "Return MAP's value for KEY if MAP is a keymap; otherwise defer.
With TESTFN, scan the event keys with that test."
  (if (keymapp map)
      (map-extras--elt key map default testfn)
    (cl-call-next-method)))

(cl-defmethod map-put! :around ((map list) key value &optional _testfn)
  "Define KEY as VALUE in MAP if MAP is a keymap; otherwise defer."
  (if (keymapp map)
      (define-key map (vector key) value)
    (cl-call-next-method)))

;;; Char-table

(defun map-extras--char-table-key-p (key)
  "Return non-nil when KEY addresses characters in a char-table.
KEY is a character code or a cons `(FROM . TO)' of character codes
with FROM not greater than TO."
  (or (characterp key)
      (and (consp key)
           (characterp (car key))
           (characterp (cdr key))
           (<= (car key) (cdr key)))))

(cl-defmethod mapp ((_map char-table))
  "Char-tables always count as maps."
  t)

(cl-defmethod map-do (function (map char-table))
  "Call FUNCTION on each non-nil entry of the char-table MAP.
KEY is a character code or a cons `(FROM . TO)'.  Range conses are
copied before FUNCTION sees them because `map-char-table' reuses
its range cons."
  (map-char-table
   (lambda (key value)
     (funcall function
              (if (consp key)
                  (cons (car key) (cdr key))
                key)
              value))
   map))

(cl-defmethod map-elt ((map char-table) key &optional default testfn)
  "Return MAP's value for KEY (a char-table), or DEFAULT if absent.
KEY is a character code or a cons `(FROM . TO)'; a range returns the
value at FROM like `char-table-range'.  Unknown keys fall back to
the scan with TESTFN when TESTFN is non-nil."
  (if (map-extras--char-table-key-p key)
      (char-table-range map key)
    (if testfn
        (map-extras--elt key map default testfn)
      default)))

(cl-defmethod map-put! ((map char-table) key value &optional _testfn)
  "Set MAP's KEY to VALUE (a char-table).
KEY is a character code or a cons `(FROM . TO)'.  TESTFN is accepted
for protocol compatibility but unused.  Unknown keys signal
`user-error'."
  (if (map-extras--char-table-key-p key)
      (set-char-table-range map key value)
    (user-error "Cannot write key %S to %s" key 'char-table)))

(cl-defmethod map-contains-key ((_map char-table) key &optional _testfn)
  "Return non-nil if MAP's KEY is valid.
MAP is a char-table; keys are character codes and cons `(FROM . TO)'
ranges; values are not checked."
  (map-extras--char-table-key-p key))

(cl-defmethod map-delete ((map char-table) key)
  "Remove MAP's KEY by setting its entries to nil.
MAP is a char-table; KEY is a character code or a cons `(FROM . TO)'.
Other keys leave MAP unchanged."
  (when (map-extras--char-table-key-p key)
    (set-char-table-range map key nil))
  map)

(cl-defmethod map-length ((map char-table))
  "Return the number of key-value entries in the char-table MAP.
Entries are the characters and ranges yielded by `map-do'."
  (let ((count 0))
    (map-char-table (lambda (_key _value)
                      (setq count (1+ count)))
                    map)
    count))

(cl-defmethod map-apply (function (map char-table))
  "Apply FUNCTION to each entry of the char-table MAP and return a list.
Keys are character codes or cons `(FROM . TO)' ranges."
  (let (result)
    (map-do (lambda (key value)
              (push (funcall function key value) result))
            map)
    (nreverse result)))

(cl-defmethod map-values ((map char-table))
  "Return the list of values of the char-table MAP."
  (map-apply (lambda (_key value) value) map))

(cl-defmethod map-values-apply (function (map char-table))
  "Return the results of applying FUNCTION to each value of MAP."
  (map-apply (lambda (_key value) (funcall function value)) map))

;;; Marker

(map-extras--define-map-type marker "marker" "Markers"
  ((position (marker-position map))
   (buffer (marker-buffer map))))

(cl-defmethod map-do :around (function (map marker))
  "Call FUNCTION on each key-value pair of the marker MAP."
  (cl-call-next-method)
  (funcall function 'last-position (marker-last-position map)))

(cl-defmethod map-elt :around ((map marker) key &optional _default testfn)
  "Return MAP's value for KEY (a marker), or DEFAULT if absent."
  (if (and (eq key 'last-position) (not testfn))
      (marker-last-position map)
    (cl-call-next-method)))

;;; URL

;; `package-lint' rejects `with-eval-after-load' in packages, so the
;; library loads with `require' and NOERROR instead: it loads when the
;; library exists and returns nil when it does not.
(eval-when-compile
  (require 'url-parse))
(when (require 'url-parse nil t)
  (declare-function url-type "url-parse")
  (declare-function url-user "url-parse")
  (declare-function url-password "url-parse")
  (declare-function url-host "url-parse")
  (declare-function url-portspec "url-parse")
  (declare-function url-filename "url-parse")
  (declare-function url-target "url-parse")
  (declare-function url-attributes "url-parse")

  (map-extras--define-map-type url "url object" "Url objects"
    ((type (url-type map))
     (user (url-user map))
     (password (url-password map))
     (host (url-host map))
     (portspec (url-portspec map))
     (filename (url-filename map))
     (target (url-target map))
     (attributes (url-attributes map)))
    ((type (setf (url-type map) value))
     (user (setf (url-user map) value))
     (password (setf (url-password map) value))
     (host (setf (url-host map) value))
     (portspec (setf (url-portspec map) value))
     (filename (setf (url-filename map) value))
     (target (setf (url-target map) value))
     (attributes (setf (url-attributes map) value))
     (_ (user-error "Cannot write key %S to %s" key 'url)))))

;;; Ts
;; `ts' is optional: NOERROR makes the `require' nil when the library is
;; missing, and the methods stay undefined in that case.
(when (require 'ts nil t)
  (declare-function ts-second "ts")
  (declare-function ts-minute "ts")
  (declare-function ts-hour "ts")
  (declare-function ts-day "ts")
  (declare-function ts-month "ts")
  (declare-function ts-year "ts")
  (map-extras--define-map-type ts "timestamp" "Timestamps"
    ((year (ts-year map))
     (month (ts-month map))
     (day (ts-day map))
     (hour (ts-hour map))
     (minute (ts-minute map))
     (second (ts-second map)))))

;;; Tree-sitter nodes

;; `treesit-node' is an opaque C type, so `cl-generic' has no class for it.
;; This generalizer makes it usable as a `cl-defmethod' specializer.
(cl-generic-define-generalizer map-extras--treesit-node-generalizer
  10
  (lambda (name &rest _) `(type-of ,name))
  (lambda (tag &rest _)
    (and (eq tag 'treesit-node) '(treesit-node))))

(cl-defmethod cl-generic-generalizers :extra "map-extras-treesit-node"
  ((_specializer (eql treesit-node)))
  "Support `treesit-node' as a `cl-defmethod' specializer."
  (list map-extras--treesit-node-generalizer))

;; `treesit' is built-in when Emacs has tree-sitter support; NOERROR keeps
;; the package loadable otherwise.
(when (require 'treesit nil t)
  (declare-function treesit-node-type "treesit")
  (declare-function treesit-node-start "treesit")
  (declare-function treesit-node-end "treesit")
  (declare-function treesit-node-parent "treesit")
  (declare-function treesit-node-parser "treesit")
  (declare-function treesit-node-language "treesit")
  (declare-function treesit-node-check "treesit")
  (declare-function treesit-node-field-name "treesit")
  (declare-function treesit-node-index "treesit")
  (declare-function treesit-node-child-count "treesit")

  (map-extras--define-map-type treesit-node "tree-sitter node"
    "Tree-sitter nodes"
    ((type (treesit-node-type map))
     (start (treesit-node-start map))
     (end (treesit-node-end map))
     (parent (treesit-node-parent map))
     (parser (treesit-node-parser map))
     (language (treesit-node-language map))
     (named (treesit-node-check map 'named))
     (missing (treesit-node-check map 'missing))
     (extra (treesit-node-check map 'extra))
     (has-error (treesit-node-check map 'has-error))
     (outdated (treesit-node-check map 'outdated))
     (live (treesit-node-check map 'live))
     (field-name (treesit-node-field-name map))
     (index (treesit-node-index map))
     (child-count (treesit-node-child-count map)))
    nil
    "Only cheap structural keys here: `treesit-node-text' and
`treesit-node-children' are deliberately excluded from iteration; call
them directly when needed."))

;;; Macros

(defmacro map-extras-define-for-struct (struct keys &optional writable)
  "Define `map.el' methods for `cl-defstruct' STRUCT with slots KEYS.
Each slot must have a STRUCT-<slot> accessor.

With WRITABLE non-nil, also define `map-put!' writing through the
same accessors; unknown keys signal `user-error'.  Without it the
struct stays read-only."
  `(progn
     (cl-defmethod mapp ((_map ,struct))
       t)
     (cl-defmethod map-do (function (map ,struct))
       ,@(mapcar (lambda (slot)
                   (let ((accessor (intern (format "%s-%s" struct slot))))
                     `(funcall function ',slot (,accessor map))))
                 keys))
     (cl-defmethod map-elt ((map ,struct) key &optional default testfn)
       "Return MAP's value for KEY (a struct defined via
`map-extras-define-for-struct'), or DEFAULT if absent.
Fast path: a slot is read directly.  With TESTFN, fall to the
scan with that test."
       (if testfn
           (map-extras--elt key map default testfn)
         (pcase key
           ,@(mapcar (lambda (slot)
                       (let ((accessor (intern (format "%s-%s" struct slot))))
                         `(',slot (,accessor map))))
                     keys)
           (_ (map-extras--elt key map default)))))
     ,@(when writable
         `((cl-defmethod map-put! ((map ,struct) key value &optional _testfn)
             (pcase key
               ,@(mapcar (lambda (slot)
                           (let ((accessor
                                  (intern (format "%s-%s" struct slot))))
                             `(',slot (setf (,accessor map) value))))
                         keys)
               (_ (user-error "Cannot write key %S to %s" key ',struct))))))))

(cl-defstruct map-extras-transformer inner key-to key-from)

(defun map-extras--transformer-map (transformer)
  "Return the inner map of TRANSFORMER.
An inner map given as a symbol is dereferenced via `symbol-value'."
  (let ((inner (map-extras-transformer-inner transformer)))
    (if (symbolp inner)
        (symbol-value inner)
      inner)))
(cl-defmethod mapp ((_map map-extras-transformer))
  "Transformers always count as maps."
  t)
(cl-defmethod map-elt ((map map-extras-transformer)
                       key &optional default testfn)
  "Return MAP's value for the translated KEY, or DEFAULT if absent.
MAP is a map-extras-transformer; its inner map is looked up with
KEY translated by `key-from'.  TESTFN passes through to the inner
lookup."
  (let ((inner (map-extras--transformer-map map))
        (from (map-extras-transformer-key-from map)))
    (map-elt inner (funcall from map key) default testfn)))
(cl-defmethod map-keys ((map map-extras-transformer))
  "Return the translated keys of the inner map of the transformer MAP."
  (let ((inner (map-extras--transformer-map map))
        (to (map-extras-transformer-key-to map)))
    (mapcar (lambda (key)
              (funcall to map key))
            (map-keys inner))))

(cl-defmethod map-do (function (map map-extras-transformer))
  "Call FUNCTION on each translated key-value pair of MAP.
MAP is a map-extras-transformer."
  (let ((inner (map-extras--transformer-map map))
        (to (map-extras-transformer-key-to map)))
    (map-do (lambda (key value)
              (funcall function (funcall to map key) value))
            inner)))

(defun map-extras-make-transformer-via-extension (map extension)
  "Return a transformer over MAP that appends EXTENSION to keys.
Lookups strip a trailing EXTENSION from the requested key before
searching MAP; iteration adds it to every inner key.  This avoids
`string-remove-suffix' (subr-x), which is not always available at
runtime."
  (make-map-extras-transformer
   :inner map
   :key-from (lambda (_map key)
               (if (string-suffix-p extension key)
                   (substring key 0 (- (length key) (length extension)))
                 key))
   :key-to (lambda (_map key)
             (concat key extension))))

;;; Generic EIEIO objects

;; One set of methods for any EIEIO object: slots become keys.  More
;; specific methods (e.g. a class defining its own map-do) always win,
;; since eieio-default-superclass is the root of the class hierarchy.
(defun map-extras--slot-name (descriptor)
  "Return the name of the EIEIO slot described by DESCRIPTOR.
Wraps the internal `cl--slot-descriptor-name' so that this file's
single dependency on that internal API lives in one place."
  (cl--slot-descriptor-name descriptor))

(cl-defmethod mapp ((_map eieio-default-superclass))
  "Any EIEIO object counts as a map over its public, bound slots."
  t)

(cl-defmethod map-do (function (map eieio-default-superclass))
  "Call FUNCTION on each public, bound slot of the EIEIO object MAP.
Slots named --* are internal and hidden regardless of bound state."
  (dolist (slot (eieio-class-slots (eieio-object-class map)))
    (let ((name (map-extras--slot-name slot)))
      (unless (string-prefix-p "--" (symbol-name name))
        (when (slot-boundp map name)
          (funcall function name (eieio-oref map name)))))))

(cl-defmethod map-elt ((map eieio-default-superclass)
                       key &optional default testfn)
  "Return MAP's slot value for KEY, or DEFAULT if absent.
Fast path: a bound, public slot is read directly.  With TESTFN,
internal `--*' slots and unknown names fall to the scan, which
skips them exactly like `map-do' does."
  (if (and (not testfn)
           (symbolp key)
           (slot-exists-p map key)
           (not (string-prefix-p "--" (symbol-name key)))
           (slot-boundp map key))
      (eieio-oref map key)
    (map-extras--elt key map default testfn)))

(cl-defmethod map-put! ((map eieio-default-superclass)
                        key value &optional _testfn)
  "Set MAP's KEY to VALUE (an EIEIO object).
Mirror the read path: `map-do' never exposes `--*' slots or
unknown slot names, so writing them through `map-put!' is an
error too."
  (if (and (symbolp key)
           (slot-exists-p map key)
           (not (string-prefix-p "--" (symbol-name key))))
      (setf (eieio-oref map key) value)
    (user-error "Cannot write key %S to %s" key (eieio-object-class map))))

(provide 'map-extras)
;;; map-extras.el ends here
