# Creative decisions • internal production only

On 23 December the creator resolved the eleven exceptions in the [shot book](../../../handoff/cg-1223/01-direction.md). These permissions apply to the following work. They do not approve a take, performer, account status, price, public trailer, payment or a release. All gameplay recordings after the checkpoint still need a real grant, separately from an independent performance.

| Card | Agreed scope | Check in the actual material |
| --- | --- | --- |
| B07 | Use one verified project toll after the relay is clear, when clapper meets casting. | No toll from pulling the winch, reaching 100% with enemies alive, a loaded checkpoint, a second pass through the same phase or visible recoil. |
| F08 | Independent 55 mm interior view only. Dean has a different, damaged opening. | Cloth along the break moves slightly. No glass condensation across an opening. Ward remains outside. |
| F09 | 123-frame independent 50 mm shot. Only the small hand and sleeve appear in the cabin. Use the shoulder strap, the intact glass and Seven's faint reflection. No ticket. | Hook, tension, lift, release the cushion. The satchel keeps its straps. Hold the vacant seat for the final half second. |
| F10 | Independent 40 mm insert. | Follow the outward turn toward the closed track and South Yard. No handing over a ticket and no unlocking motion. |
| F11 | Independent 75 mm insert. | One small nod before shouldering the gun. The reflection clears. Leave the seat empty. No boarding. |
| D04 | Rebuild the jammed wrench only in an independent study. | The original lift gear is far from the real cylinder. This proposed local assembly must not imply an existing link or move the playable quest object. |
| D06 | Show a reaction only after active reading with the cylinder held. | No text on the clean hand shot. No automatic reveal, audible record, timer, forced camera or change to the mission. |
| E02 | Show two distinct routes and retain their actual timing. | Default bridge drop 7.8 s. Counterweight before depositing the cylinder gives 4.6 s. The approximate spoken value is not the mechanical time. |
| E07 | Use the real approach to the lever. | No mirroring or forced turn. From Order52 the marked heading puts the boarding point 82.64° left and aiming at the lever puts it 136.64° behind to the left. The mark does not prove an unobstructed view. |
| R01 | Use the two existing feet and the cushion. | Support follows contact. No new strut or insert. |
| R04 | Include the existing ticket and roll call only in the private 501-frame review. | Do not include a spoiler image in the public deck or trailer. Keep original text, a single nod and the exact master clock. |

## Scale and placement

The [original plates](reference/v000/overview.png) and [measurements](reference/v000/result.json) came from 18 actual component captures. Coordinates are metres, Y up. A 36 × 20.25 mm gate and a fixed 50 mm lens give a 39.598° horizontal angle on the calibration panels. Check the marker plane before measuring an off-plane detail. The red shoulders and open palm on the comparison plates are the pre-correction version.

Use Bay0 at local x = 0, Seat0 and the intact pane at z = 0.014. The seat spans x = ±0.651. Its cushion edge is at z = 0.634. The original bag starts at (0.29, 0.465, 0.38). Its shoulder strap reaches y = 0.676071. The old handle target y = 0.794 is 117.929 mm above this strap. Do not replay the old lift. The next bay to camera left or right must be physically distinct, with centres spaced by 1.6 m. Use one consistent adjacent bay for Dean. Interior is toward +Z. Keep Seven on the −Z side until actual boarding. Neither the optional composition nor the lighting creates a carriage in the real foundry.

## Source sound

[Original generator](../../../../game/d54/m1_belfry/source/gen_bell_toll.py) and [archived project sound](../../../../game/d54/m1_belfry/audio/bell_toll.wav) were auditioned and compared. Isolated regeneration matched all 211,680 samples of mono 44.1 kHz, PCM16 over 4.8 s. Both SHA-256 values are `8e6b00e12be6bfc22bc2554199f68d602483e1cbaf36d0723ea4e941ebe49689`. The existing FieldBelfry override left the inherited stream empty. Record the original and the new binding separately. Only an anti-click treatment up to 3 ms may precede the unchanged tail. The first sample of the archived take is 22,936. Never replace a missing actor with a soundalike.
