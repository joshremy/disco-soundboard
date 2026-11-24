const { Regex } = require('@companion-module/base')

const DEFAULT_PORT = 34726

/** The connection's settings: pick a Disco found on the network, or type its address. */
function getConfigFields() {
	return [
		{
			type: 'static-text',
			id: 'intro',
			width: 12,
			label: '',
			value:
				'Control the <b>Disco</b> soundboard on a Mac. In Disco, open <b>Settings › Remote</b> and make sure ' +
				'<i>Allow remote control over the network</i> is on. If Disco runs on this computer, use 127.0.0.1.',
		},
		{
			type: 'bonjour-device',
			id: 'bonjourHost',
			label: 'Disco on the network',
			width: 12,
		},
		{
			type: 'textinput',
			id: 'host',
			label: 'Mac address (IP or name)',
			width: 8,
			default: '127.0.0.1',
			regex: Regex.HOSTNAME,
			isVisible: (options) => !options['bonjourHost'],
		},
		{
			type: 'number',
			id: 'port',
			label: 'Port',
			width: 4,
			default: DEFAULT_PORT,
			min: 1,
			max: 65535,
			isVisible: (options) => !options['bonjourHost'],
		},
		{
			type: 'number',
			id: 'pollInterval',
			label: 'Update every (ms)',
			tooltip: 'How often to check what is playing. Lower is snappier; 250 ms suits most setups.',
			width: 6,
			default: 250,
			min: 100,
			max: 5000,
		},
	]
}

/** Where to reach Disco: the Bonjour pick ("10.0.0.5:34726") or the manual fields. */
function resolveAddress(config) {
	const picked = typeof config?.bonjourHost === 'string' ? config.bonjourHost.trim() : ''
	if (picked) {
		const colon = picked.lastIndexOf(':')
		const host = colon > 0 ? picked.slice(0, colon) : picked
		const port = colon > 0 ? Number(picked.slice(colon + 1)) : DEFAULT_PORT
		if (host && port > 0) return { host: host.replace(/^\[|\]$/g, ''), port }
	}
	const host = typeof config?.host === 'string' ? config.host.trim() : ''
	const port = Number(config?.port) || DEFAULT_PORT
	return host ? { host, port } : null
}

module.exports = { getConfigFields, resolveAddress, DEFAULT_PORT }
