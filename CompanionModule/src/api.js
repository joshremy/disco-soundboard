/** A small client for Disco's HTTP API (see Disco › Settings › Remote, or GET /api). */
class DiscoClient {
	constructor(host, port, timeoutMs = 2500) {
		const hostPart = host.includes(':') ? `[${host}]` : host // IPv6 literals need brackets
		this.baseUrl = `http://${hostPart}:${port}`
		this.timeoutMs = timeoutMs
	}

	/** GET a JSON endpoint. Throws with Disco's own error message when it reports one. */
	async get(path) {
		const response = await fetch(this.baseUrl + path, {
			signal: AbortSignal.timeout(this.timeoutMs),
			headers: { Accept: 'application/json' },
		})
		let body = null
		try {
			body = await response.json()
		} catch {
			body = null
		}
		if (!response.ok || body?.ok === false) {
			const error = new Error(body?.error || `Disco answered ${response.status}`)
			error.status = response.status
			throw error
		}
		return body ?? {}
	}

	/** GET a binary file (e.g. an icon PNG) as base64, or null if Disco has none. */
	async getBase64(path) {
		const response = await fetch(this.baseUrl + path, { signal: AbortSignal.timeout(this.timeoutMs) })
		if (!response.ok) return null
		return Buffer.from(await response.arrayBuffer()).toString('base64')
	}
}

/** Encodes one path segment (a profile or button name) for a Disco URL. */
function segment(value) {
	return encodeURIComponent(String(value))
}

module.exports = { DiscoClient, segment }
