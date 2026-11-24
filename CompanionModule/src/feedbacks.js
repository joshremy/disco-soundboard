const {
	ACCENT,
	WHITE,
	STOP_RED,
	ONLINE_GREEN,
	soundByRef,
	soundByPad,
	soundByKey,
	formatRemaining,
	textSizeUnderIcon,
	discoColor,
	buttonChoices,
	keyChoices,
	profileChoices,
} = require('./state')

/** Options for the "look like Disco" feedbacks. */
const LOOK_OPTIONS = [
	{ type: 'checkbox', id: 'icon', label: 'Show the button’s icon', default: true },
	{ type: 'checkbox', id: 'time', label: 'Show time left while playing', default: true },
	{ type: 'checkbox', id: 'dim', label: 'Dim when not playing (lights up while playing)', default: true },
]

/**
 * A Stream Deck key styled like the Disco button: its colour, name and icon, lit while it
 * plays (with the time left). An empty pad/key returns nothing, so the button's own text shows.
 */
function lookFor(self, sound, options) {
	if (!sound) return {}
	const playing = self.state.playing.get(sound.id)
	const dim = options.dim !== false && !playing
	const darkText = !dim && String(sound.textColorHex).toUpperCase() !== '#FFFFFF'
	const lines = [sound.name]
	if (playing && options.time !== false) lines.push(formatRemaining(playing.remaining))
	const style = {
		text: lines.join('\n'),
		size: 'auto',
		bgcolor: discoColor(sound.colorHex, dim ? 0.55 : 0),
		color: darkText ? discoColor(sound.textColorHex) : WHITE,
		alignment: 'center:center',
	}
	if (options.icon !== false && sound.icon) {
		const png = self.iconFor(sound, darkText ? 'dark' : 'light')
		if (png) {
			// The image covers the whole key with the icon drawn in its top part, so the name
			// sits underneath at a size that fits below it.
			style.png64 = png
			style.pngalignment = 'center:center'
			style.alignment = 'center:bottom'
			style.size = textSizeUnderIcon(style.text)
		}
	}
	return style
}

function getFeedbackDefinitions(self) {
	const state = self.state
	const buttons = buttonChoices(state)
	const keys = keyChoices(state)
	const profiles = profileChoices(state)
	const playingStyle = { bgcolor: ACCENT, color: WHITE }
	const isPlaying = (sound) => !!sound && self.state.playing.has(sound.id)
	const buttonOption = { type: 'dropdown', id: 'button', label: 'Button', default: buttons[0]?.id ?? '', choices: buttons, allowCustom: true }
	const padOption = { type: 'number', id: 'pad', label: 'Pad number', default: 1, min: 1, max: 256 }
	const keyOption = { type: 'dropdown', id: 'key', label: 'Key', default: keys[0]?.id ?? 'Q', choices: keys, allowCustom: true }

	return {
		pad_look: {
			type: 'advanced',
			name: 'Pad: look like Disco',
			description: 'Shows the pad’s name, colour and icon from Disco, lit while it plays. Follows whatever is on that pad.',
			options: [padOption, ...LOOK_OPTIONS],
			callback: (feedback) => lookFor(self, soundByPad(self.state, feedback.options.pad), feedback.options),
		},
		key_look: {
			type: 'advanced',
			name: 'Key: look like Disco',
			description: 'Shows the name, colour and icon of the sound on a Disco key, lit while it plays.',
			options: [keyOption, ...LOOK_OPTIONS],
			callback: (feedback) => lookFor(self, soundByKey(self.state, feedback.options.key), feedback.options),
		},
		button_look: {
			type: 'advanced',
			name: 'Button: look like Disco',
			description: 'Shows a chosen button’s name, colour and icon, lit while it plays.',
			options: [buttonOption, ...LOOK_OPTIONS],
			callback: (feedback) => lookFor(self, soundByRef(self.state, feedback.options.button), feedback.options),
		},
		pad_playing: {
			type: 'boolean',
			name: 'Pad is playing',
			defaultStyle: playingStyle,
			options: [padOption],
			callback: (feedback) => isPlaying(soundByPad(self.state, feedback.options.pad)),
		},
		key_playing: {
			type: 'boolean',
			name: 'Key’s sound is playing',
			defaultStyle: playingStyle,
			options: [keyOption],
			callback: (feedback) => isPlaying(soundByKey(self.state, feedback.options.key)),
		},
		button_playing: {
			type: 'boolean',
			name: 'Button is playing',
			defaultStyle: playingStyle,
			options: [buttonOption],
			callback: (feedback) => isPlaying(soundByRef(self.state, feedback.options.button)),
		},
		anything_playing: {
			type: 'boolean',
			name: 'Anything is playing',
			description: 'True while any Disco sound plays — handy on a Stop All button.',
			defaultStyle: { bgcolor: STOP_RED, color: WHITE },
			options: [],
			callback: () => self.state.playing.size > 0,
		},
		profile_active: {
			type: 'boolean',
			name: 'Profile is open',
			defaultStyle: { bgcolor: ACCENT, color: WHITE },
			options: [{ type: 'dropdown', id: 'profile', label: 'Profile', default: profiles[0]?.id ?? '', choices: profiles, allowCustom: true }],
			callback: (feedback) =>
				String(feedback.options.profile ?? '').localeCompare(self.state.activeProfile, undefined, { sensitivity: 'accent' }) === 0,
		},
		connected: {
			type: 'boolean',
			name: 'Disco is online',
			description: 'True while Companion is connected to Disco.',
			defaultStyle: { bgcolor: ONLINE_GREEN, color: WHITE },
			options: [],
			callback: () => self.state.connected,
		},
		disconnected: {
			type: 'boolean',
			name: 'Disco is offline',
			description: 'True when Companion can’t reach Disco (quit, asleep, or remote control turned off).',
			defaultStyle: { bgcolor: STOP_RED, color: WHITE },
			options: [],
			callback: () => !self.state.connected,
		},
	}
}

/** Feedbacks that change while sounds play (re-checked as time passes). */
const PLAYBACK_FEEDBACKS = ['pad_look', 'key_look', 'button_look', 'pad_playing', 'key_playing', 'button_playing', 'anything_playing']

module.exports = { getFeedbackDefinitions, PLAYBACK_FEEDBACKS }
