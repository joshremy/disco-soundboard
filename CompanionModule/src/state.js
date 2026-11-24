const { combineRgb } = require('@companion-module/base')

/** Disco's accent pink, used for "playing" and "active" highlights. */
const ACCENT = combineRgb(250, 92, 204)
const WHITE = combineRgb(255, 255, 255)
const BLACK = combineRgb(0, 0, 0)
const DARK = combineRgb(28, 25, 38)
const STOP_RED = combineRgb(229, 72, 77)
const ONLINE_GREEN = combineRgb(46, 160, 67)

/** Everything the module knows about Disco, refreshed by polling. */
function emptyState() {
	return {
		connected: false,
		revision: null,
		sounds: [],
		gridColumns: 8,
		gridRows: 4,
		profiles: [],
		activeProfile: '',
		volume: 0,
		/** Button id → { elapsed, remaining (null when looping), name } */
		playing: new Map(),
		/** Playing order (most recent last), for "now playing". */
		playingOrder: [],
		/** Every key Disco can assign, for dropdowns: [{ name, code }] */
		keys: [],
	}
}

function soundById(state, id) {
	return state.sounds.find((s) => s.id === id)
}

function soundByPad(state, pad) {
	const n = Number(pad)
	return Number.isInteger(n) ? state.sounds.find((s) => s.pad === n) : undefined
}

function soundByKey(state, key) {
	const wanted = normalizeKey(key)
	return wanted ? state.sounds.find((s) => s.key && normalizeKey(s.key) === wanted) : undefined
}

/** A button by id, pad number or exact name (ignoring case). */
function soundByRef(state, ref) {
	const text = String(ref ?? '').trim()
	if (!text) return undefined
	return (
		soundById(state, text) ||
		(/^\d+$/.test(text) ? soundByPad(state, Number(text)) : undefined) ||
		state.sounds.find((s) => s.name.localeCompare(text, undefined, { sensitivity: 'accent' }) === 0)
	)
}

function normalizeKey(name) {
	return String(name ?? '')
		.toLowerCase()
		.replace(/\s+/g, '')
}

/** Pads to offer: every cell of Disco's grid, plus any button placed further down. */
function padCount(state) {
	const cells = Math.max(1, state.gridColumns) * Math.max(1, state.gridRows)
	const highest = state.sounds.reduce((max, s) => Math.max(max, s.pad || 0), 0)
	return Math.min(256, Math.max(cells, highest))
}

const SYMBOL_NAMES = {
	'`': 'grave',
	'-': 'minus',
	'=': 'equal',
	'[': 'lbracket',
	']': 'rbracket',
	'\\': 'backslash',
	';': 'semicolon',
	"'": 'quote',
	',': 'comma',
	'.': 'period',
	'/': 'slash',
	'*': 'asterisk',
	'+': 'plus',
}

/** A key name as a variable id: "Q" → "q", "Num /" → "num_slash", "Page Up" → "page_up". */
function keyVariableName(name) {
	return String(name)
		.split('')
		.map((c) => (SYMBOL_NAMES[c] ? `_${SYMBOL_NAMES[c]}_` : c))
		.join('')
		.toLowerCase()
		.replace(/[^a-z0-9]+/g, '_')
		.replace(/^_+|_+$/g, '')
}

/** "-0:07", "LOOP" for a looping sound (null), or "" when unknown. */
function formatRemaining(seconds) {
	if (seconds === null) return 'LOOP'
	if (seconds === undefined || !Number.isFinite(Number(seconds))) return ''
	const total = Math.max(0, Math.ceil(Number(seconds)))
	return `-${Math.floor(total / 60)}:${String(total % 60).padStart(2, '0')}`
}

/** "0:12" */
function formatElapsed(seconds) {
	const total = Math.max(0, Math.floor(Number(seconds) || 0))
	return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, '0')}`
}

function hexToRgb(hex) {
	const match = /^#?([0-9a-f]{6})$/i.exec(String(hex ?? ''))
	if (!match) return { r: 92, g: 99, b: 120 }
	const n = parseInt(match[1], 16)
	return { r: (n >> 16) & 255, g: (n >> 8) & 255, b: n & 255 }
}

/** A Disco colour as a Companion colour, optionally darkened (0 = as is, 1 = black). */
function discoColor(hex, darken = 0) {
	const { r, g, b } = hexToRgb(hex)
	const k = 1 - Math.min(1, Math.max(0, darken))
	return combineRgb(Math.round(r * k), Math.round(g * k), Math.round(b * k))
}

/**
 * The largest text size (in Companion's 72-pixel key units) at which `text` fits under an
 * icon drawn in the top 41% of the key. Companion wraps text at spaces itself, so this
 * estimates that wrapping with an average bold-character width.
 */
function textSizeUnderIcon(text, { width = 66, height = 40 } = {}) {
	for (const size of [14, 13, 12, 11, 10, 9]) {
		const perLine = Math.max(1, Math.floor(width / (size * 0.57)))
		let lines = 0
		for (const paragraph of String(text).split('\n')) {
			let used = 0
			lines++
			for (const word of paragraph.split(/\s+/).filter(Boolean)) {
				const length = word.length
				if (used === 0) {
					lines += Math.max(0, Math.ceil(length / perLine) - 1)
					used = length % perLine || perLine
				} else if (used + 1 + length <= perLine) {
					used += 1 + length
				} else {
					lines += Math.ceil(length / perLine)
					used = length % perLine || perLine
				}
			}
		}
		if (lines * size * 1.18 <= height) return size
	}
	return 9
}

/** Dropdown choices for every button: "Pad 3 · Q — Applause". */
function buttonChoices(state) {
	return state.sounds.map((s) => {
		const where = [s.pad ? `Pad ${s.pad}` : null, s.key ? `${s.key} key` : null].filter(Boolean).join(' · ')
		return { id: s.id, label: where ? `${where} — ${s.name}` : s.name }
	})
}

function keyChoices(state) {
	const names = state.keys.length ? state.keys.map((k) => k.name) : [...new Set(state.sounds.map((s) => s.key).filter(Boolean))]
	return names.map((name) => ({ id: name, label: name }))
}

function profileChoices(state) {
	return state.profiles.map((name, index) => ({ id: name, label: `${index + 1}. ${name}` }))
}

module.exports = {
	ACCENT,
	WHITE,
	BLACK,
	DARK,
	STOP_RED,
	ONLINE_GREEN,
	emptyState,
	soundById,
	soundByPad,
	soundByKey,
	soundByRef,
	padCount,
	keyVariableName,
	formatRemaining,
	formatElapsed,
	textSizeUnderIcon,
	discoColor,
	buttonChoices,
	keyChoices,
	profileChoices,
}
