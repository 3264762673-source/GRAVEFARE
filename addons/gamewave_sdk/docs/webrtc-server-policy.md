# Optional native server SCTP policy

The standard SDK and browser clients keep their normal transport behavior.
A separately built server WebRTC provider can support the deployment variable
`GW_EXPERIMENT_SCTP_APP_CONTROL=1`. This is an advanced operator option, not a
project setting or a game API. The stock provider does not implement it.

On that provider, only the exact value `1` enables the policy. Set it before
the server starts; the native stack reads it once at initialization. It applies
to all SCTP associations/channels in that process. Changing the environment
during a connection does not change the active policy. Leave the variable unset
to retain the provider's upstream SCTP path, or restart without it to roll back.

The option bypasses congestion-window send gates while retaining receiver
credit and the native protocol's reliability/partial reliability. It does not
supply application pacing, remove queue limits, or improve the browser's own
SCTP sending window. Use it only with application admission, bounded queues and
measured pacing. Do not infer delivery from a successful native submission.

No client extension, game rule, simulation cadence, packet format, or Netfox
change is required. The SDK's bundled native dependency remains the stock
version; enabling an environment variable alone does not replace that binary.
The server provider must be built, verified and installed by the deployment
owner. Hosted/TURN, platform compatibility, real browser behavior and weak
network steady-state validation are separate from finite formal checks.
