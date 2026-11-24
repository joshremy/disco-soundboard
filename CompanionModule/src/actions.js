const { segment } = require('./api')
const { soundByRef, soundByKey, buttonChoices, keyChoices, profileChoices } = require('./state')

const PLAY_CHOICES = [
	{ id: 'trigger', label: 'Trigger (same as pressing its key in Disco)' },
	{ id: 'play', label: 'Play from the start' },
	{ id: 'stop', label: 'Stop (fade out)' },
	{ id: 'toggle', label: 'Toggle play / stop' },
]

/** "What to do" options shared by every way of picking a button. */
function playOptions() {
	return [
		{ type: 'dropdown', id: 'action', label: 'Do', default: 'trigger', choices: PLAY_CHOICES },
		{
			type: 'textinput',
			id: 'fade',
			label: 'Fade out over (seconds). Leave blank to use the button’s own fade-out; 0 cuts instantly.',
			default: '',
			useVariables: true,
			isVisible: (options) => options.action === 'stop',
		},
	]
}

async function fadeQuery(options, context) {
	if (options.action !== 'stop') return ''
	const raw = String(options.fade ?? '').trim()
	if (!raw) return ''
	const fade = Number(await context.parseVariablesInString(raw))
	return Number.isFinite(fade) && fade >= 0 ? `?fade=${fade}` : ''
}

async function runOnSound(self, sound, options, context) {
	const action = options.action || 'trigger'
	await self.request(`/api/sounds/${sound.id}/${action}${await fadeQuery(options, context)}`)
}

function getActionDefinitions(self) {
	const state = self.state
	const buttons = buttonChoices(state)
	const keys = keyChoices(state)
	const profiles = profileChoices(state)

	return {
		button: {
			name: 'Play / stop a button',
			description: 'Pick a button from the open profile. Typing a name or pad number also works.',
			options: [
				{
					type: 'dropdown',
					id: 'button',
					label: 'Button',
					default: buttons[0]?.id ?? '',
					choices: buttons,
					allowCustom: true,
				},
				...playOptions(),
			],
			callback: async (action, context) => {
				const ref = await context.parseVariablesInString(String(action.options.button ?? ''))
				const sound = soundByRef(self.state, ref)
				if (!sound) return self.log('warn', `No Disco button matches “${ref}” in the open profile`)
				await runOnSound(self, sound, action.options, context)
			},
		},

		pad: {
			name: 'Play / stop a pad (by number)',
			description: 'Whatever is on that grid pad in Disco — it follows the pad, not the sound.',
			options: [
				{ type: 'textinput', id: 'pad', label: 'Pad number (as shown in Disco’s grid)', default: '1', useVariables: true },
				...playOptions(),
			],
			callback: async (action, context) => {
				const pad = parseInt(await context.parseVariablesInString(String(action.options.pad ?? '')), 10)
				if (!Number.isInteger(pad) || pad < 1) return self.log('warn', `“${action.options.pad}” isn't a pad number`)
				const verb = action.options.action || 'trigger'
				await self.request(`/api/pads/${pad}/${verb}${await fadeQuery(action.options, context)}`)
			},
		},

		key: {
			name: 'Play / stop a key’s sound',
			description: 'The sound on a Disco keyboard key (Q, F1, Space, Num 5…).',
			options: [
				{ type: 'dropdown', id: 'key', label: 'Key', default: keys[0]?.id ?? 'Q', choices: keys, allowCustom: true },
				...playOptions(),
			],
			callback: async (action, context) => {
				const key = await context.parseVariablesInString(String(action.options.key ?? ''))
				const sound = soundByKey(self.state, key)
				if (!sound) return self.log('warn', `No Disco sound is on the ${key} key in the open profile`)
				await runOnSound(self, sound, action.options, context)
			},
		},

		name: {
			name: 'Play / stop a button by name',
			description: 'Matches the button’s name in the open profile (not case-sensitive). Variables work.',
			options: [{ type: 'textinput', id: 'name', label: 'Button name', default: '', useVariables: true }, ...playOptions()],
			callback: async (action, context) => {
				const name = (await context.parseVariablesInString(String(action.options.name ?? ''))).trim()
				const sound = soundByRef(self.state, name)
				if (sound) return runOnSound(self, sound, action.options, context)
				if (!name || name.includes('/')) return self.log('warn', `No Disco button is called “${name}”`)
				// Not in the cached list (maybe just renamed): let Disco look it up.
				await self.request(`/api/sounds/${segment(name)}/${action.options.action || 'trigger'}${await fadeQuery(action.options, context)}`)
			},
		},

		stop_all: {
			name: 'Stop all sounds',
			description: 'Like Disco’s Stop All (esc). Use its fade setting, or choose one here.',
			options: [
				{
					type: 'dropdown',
					id: 'fadeMode',
					label: 'Fade',
					default: 'disco',
					choices: [
						{ id: 'disco', label: 'Disco’s Stop All fade (Settings › Playback)' },
						{ id: 'custom', label: 'Custom fade' },
						{ id: 'cut', label: 'Cut instantly' },
					],
				},
				{
					type: 'number',
					id: 'fade',
					label: 'Fade out over (seconds)',
					default: 2,
					min: 0,
					max: 30,
					step: 0.1,
					isVisible: (options) => options.fadeMode === 'custom',
				},
			],
			callback: async (action) => {
				const mode = action.options.fadeMode
				const query = mode === 'cut' ? '?fade=0' : mode === 'custom' ? `?fade=${Number(action.options.fade) || 0}` : ''
				await self.request(`/api/stop-all${query}`)
			},
		},

		volume_set: {
			name: 'Master volume: set',
			options: [{ type: 'number', id: 'volume', label: 'Volume (%)', default: 80, min: 0, max: 100, range: true }],
			callback: async (action) => {
				const volume = Math.min(100, Math.max(0, Math.round(Number(action.options.volume) || 0)))
				await self.request(`/api/volume/${volume}`)
			},
		},

		volume_adjust: {
			name: 'Master volume: up / down',
			options: [
				{
					type: 'dropdown',
					id: 'direction',
					label: 'Direction',
					default: 'up',
					choices: [
						{ id: 'up', label: 'Up' },
						{ id: 'down', label: 'Down' },
					],
				},
				{ type: 'number', id: 'step', label: 'By (%)', default: 5, min: 1, max: 50 },
			],
			callback: async (action) => {
				const direction = action.options.direction === 'down' ? 'down' : 'up'
				await self.request(`/api/volume/${direction}/${Math.max(1, Number(action.options.step) || 5)}`)
			},
		},

		profile_load: {
			name: 'Profile: open',
			description: 'Switch Disco to another profile (sounds already playing keep playing).',
			options: [
				{
					type: 'dropdown',
					id: 'profile',
					label: 'Profile',
					default: profiles[0]?.id ?? '',
					choices: profiles,
					allowCustom: true,
				},
			],
			callback: async (action, context) => {
				const profile = (await context.parseVariablesInString(String(action.options.profile ?? ''))).trim()
				if (!profile) return
				await self.request(`/api/profiles/${segment(profile)}/load`)
			},
		},

		profile_step: {
			name: 'Profile: next / previous',
			options: [
				{
					type: 'dropdown',
					id: 'direction',
					label: 'Open the',
					default: 'next',
					choices: [
						{ id: 'next', label: 'Next profile' },
						{ id: 'previous', label: 'Previous profile' },
					],
				},
			],
			callback: async (action) => {
				await self.request(`/api/profiles/${action.options.direction === 'previous' ? 'previous' : 'next'}`)
			},
		},
	}
}

module.exports = { getActionDefinitions }
