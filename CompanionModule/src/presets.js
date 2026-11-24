const { combineRgb } = require('@companion-module/base')
const { ACCENT, WHITE, DARK, STOP_RED, ONLINE_GREEN, discoColor, keyVariableName, textSizeUnderIcon } = require('./state')

const DIM_RED = combineRgb(110, 28, 34)
const LOOK = { icon: true, time: true, dim: true }

/** How a Disco button looks, for the preset list's preview. */
function previewOf(self, sound) {
	const dark = String(sound.textColorHex).toUpperCase() !== '#FFFFFF'
	const style = {
		text: sound.name,
		size: 'auto',
		color: dark ? discoColor(sound.textColorHex) : WHITE,
		bgcolor: discoColor(sound.colorHex),
	}
	const png = sound.icon ? self.iconFor(sound, dark ? 'dark' : 'light') : null
	if (png) Object.assign(style, { png64: png, pngalignment: 'center:center', alignment: 'center:bottom', size: textSizeUnderIcon(sound.name) })
	return style
}

function button(category, name, style, down, feedbacks = [], extra = {}) {
	return {
		type: 'button',
		category,
		name,
		style: { size: 'auto', color: WHITE, bgcolor: DARK, ...style },
		steps: [{ down, up: [] }],
		feedbacks,
		...extra,
	}
}

function getPresetDefinitions(self) {
	const state = self.state
	const v = (name) => `$(${self.label}:${name})`
	const presets = {}

	// Pads: one key per grid pad with a sound. Each follows its pad, so editing in Disco
	// (renaming, recolouring, moving sounds) updates the Stream Deck too.
	for (const sound of state.sounds.filter((s) => s.pad).sort((a, b) => a.pad - b.pad)) {
		presets[`pad_${sound.pad}`] = button(
			'Pads',
			`Pad ${sound.pad}: ${sound.name}`,
			{ text: `Pad ${sound.pad}` },
			[{ actionId: 'pad', options: { pad: String(sound.pad), action: 'trigger', fade: '' } }],
			[{ feedbackId: 'pad_look', options: { pad: sound.pad, ...LOOK } }],
			{ previewStyle: previewOf(self, sound) }
		)
	}

	// Keys: one per keyboard-key button.
	for (const sound of state.sounds.filter((s) => s.key)) {
		presets[`key_${keyVariableName(sound.key)}`] = button(
			'Keys',
			`${sound.key} key: ${sound.name}`,
			{ text: sound.key },
			[{ actionId: 'key', options: { key: sound.key, action: 'trigger', fade: '' } }],
			[{ feedbackId: 'key_look', options: { key: sound.key, ...LOOK } }],
			{ previewStyle: previewOf(self, sound) }
		)
	}

	// Control
	presets.stop_all = button(
		'Control',
		'Stop all (fade) — lights up while anything plays',
		{ text: 'STOP\nALL', bgcolor: DIM_RED },
		[{ actionId: 'stop_all', options: { fadeMode: 'disco', fade: 2 } }],
		[{ feedbackId: 'anything_playing', options: {}, style: { bgcolor: STOP_RED, color: WHITE } }]
	)
	presets.cut_all = button(
		'Control',
		'Cut all (no fade)',
		{ text: 'CUT\nALL', bgcolor: DIM_RED },
		[{ actionId: 'stop_all', options: { fadeMode: 'cut', fade: 0 } }],
		[{ feedbackId: 'anything_playing', options: {}, style: { bgcolor: STOP_RED, color: WHITE } }]
	)
	presets.stop_all_slow = button(
		'Control',
		'Stop all with a slow 5-second fade',
		{ text: 'FADE\nALL\n5s', bgcolor: DIM_RED },
		[{ actionId: 'stop_all', options: { fadeMode: 'custom', fade: 5 } }],
		[{ feedbackId: 'anything_playing', options: {}, style: { bgcolor: STOP_RED, color: WHITE } }]
	)
	presets.now_playing = button(
		'Control',
		'Now playing (name and time left)',
		{ text: `${v('now_playing_last')}\n${v('now_playing_remaining')}`, size: '14' },
		[],
		[{ feedbackId: 'anything_playing', options: {}, style: { bgcolor: ACCENT, color: WHITE } }]
	)
	presets.volume_up = button('Control', 'Volume up 5%', { text: `VOL +\n${v('volume')}%` }, [
		{ actionId: 'volume_adjust', options: { direction: 'up', step: 5 } },
	])
	presets.volume_down = button('Control', 'Volume down 5%', { text: `VOL -\n${v('volume')}%` }, [
		{ actionId: 'volume_adjust', options: { direction: 'down', step: 5 } },
	])
	presets.volume_full = button('Control', 'Volume to 100%', { text: 'VOL\n100%' }, [
		{ actionId: 'volume_set', options: { volume: 100 } },
	])
	presets.status = button(
		'Control',
		'Disco connection (green when online, red when offline)',
		{ text: 'DISCO' },
		[],
		[
			{ feedbackId: 'connected', options: {}, style: { bgcolor: ONLINE_GREEN, color: WHITE, text: 'DISCO\nONLINE' } },
			{ feedbackId: 'disconnected', options: {}, style: { bgcolor: STOP_RED, color: WHITE, text: 'DISCO\nOFFLINE' } },
		],
		{ previewStyle: { text: 'DISCO\nONLINE', size: 'auto', color: WHITE, bgcolor: ONLINE_GREEN } }
	)

	// Profiles
	state.profiles.forEach((name, index) => {
		presets[`profile_${index + 1}`] = button(
			'Profiles',
			`Open “${name}”`,
			{ text: name },
			[{ actionId: 'profile_load', options: { profile: name } }],
			[{ feedbackId: 'profile_active', options: { profile: name }, style: { bgcolor: ACCENT, color: WHITE } }]
		)
	})
	presets.profile_next = button('Profiles', 'Next profile', { text: 'NEXT\nPROFILE' }, [
		{ actionId: 'profile_step', options: { direction: 'next' } },
	])
	presets.profile_previous = button('Profiles', 'Previous profile', { text: 'PREV\nPROFILE' }, [
		{ actionId: 'profile_step', options: { direction: 'previous' } },
	])
	presets.profile_current = button('Profiles', 'Open profile’s name', { text: `${v('profile')}`, size: '14' }, [])

	return presets
}

module.exports = { getPresetDefinitions }
