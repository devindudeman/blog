---
title: "Recording an ECG on GrapheneOS with a $90 chest strap"
description: "Two straps, no vendor clouds: how I got a year's worth of health data onto my own phone, and what it took to teach Gadgetbridge to record the Polar H10's ECG."
---

I like wearing a watch. An actual watch, not a screen I have to charge every night. That rules out most of the health-tracking market for me before privacy even comes up, and privacy comes up fast: the standard deal is a sensor on your wrist, a vendor app in the middle, and your heart rate, sleep and location in someone else's database, with a CSV export if you ask nicely.

I run GrapheneOS and I keep my data. Partly principle, partly that I don't trust what happens to health data once it leaves my hands, and partly plain curiosity about what my own body is doing at 3 a.m. So the question I set myself was narrower than "which wearable is best": for about a hundred dollars a strap, how much accurate data can I collect discreetly, without charging anything every night, and keep every byte on hardware I control?

The answer so far is two straps, two hundred dollars, and [Gadgetbridge](https://gadgetbridge.org), the FOSS Android app that talks to a few hundred wearables directly over Bluetooth. Ten days ago the second strap arrived, and I had a reason to work on Gadgetbridge itself.

## The Helio and the missing key

The Amazfit Helio Strap is a screenless band. There are no notifications to configure, nothing on it to look at, and I get about ten days on a charge. Gadgetbridge lists support as experimental, but mine syncs heart rate, HRV, SpO2, sleep stages, respiratory rate, skin temperature and stress, all into a SQLite database on the phone. On the other wrist, a watch that tells the time.

Getting paired took one concession to Amazfit. The strap needs a 16-byte auth key, and it'll only accept that key after the Zepp app has paired with it once. Once you've extracted the key you can uninstall Zepp and let Gadgetbridge take over. I lost my copy and found it again under the device's Authentication settings on my old phone. I'm glad I hadn't wiped it yet.

Gadgetbridge also writes to Health Connect. On Android 14 and up that's part of the OS. I checked a stock GrapheneOS Pixel and found `com.android.healthfitness` installed and enabled. The Home Assistant companion app reads Health Connect on the phone, so my HRV and sleep show up in Home Assistant without a line of code. Neither strap needs an account for recording, and neither does Gadgetbridge.

## Getting a waveform out of the H10

The Helio's optical sensor gives me beat timing, which is where HRV comes from. To see the shape of each beat I needed an ECG. The Polar H10 costs about $90 and streams a single-lead ECG over Bluetooth at 130 samples per second, with each sample sent as a 24-bit value in microvolts. It came out in 2017 and it's still Polar's flagship chest strap. Firmware 4.2.0 shipped in March.

Gadgetbridge could already read heart rate and RR intervals from the H10. Three weeks ago the [Withings PR](https://codeberg.org/Freeyourgadget/Gadgetbridge/pulls/7266) added a generic ECG provider interface and an ECG tab in the charts. The detail view draws the trace on proper ECG paper, exports a CSV and carries the “not for medical use” notice the maintainer insists on. Nobody had hooked a streaming sensor up to it yet.

Polar's SDK has a custom license that keeps it out of an AGPL app. Polar also publishes the protocol as a PDF. I asked the H10 for its supported ECG settings over the control point on its Polar Measurement Data service. The reply matched the figure in the PDF exactly:

```
F0 01 00 00 00 | 00 01 82 00 | 01 01 0E 00
```

The first group is a successful response to GET for ECG. The other two give one sample rate (`0x0082`, or 130 Hz) and one resolution (14 bits). I had to negotiate an MTU of 232 first or the frames came back smaller. The command to start recording is `02 00 00 01 82 00 01 01 0E 00`.

About six seconds later the data characteristic starts sending 229-byte notifications. Each one opens with a type byte and a 64-bit timestamp for the *last* sample in the frame. After the frame type come 73 signed samples, three bytes apiece.

Every frame I've received claims to be from January 2019. The strap's clock resets when it powers down, so I anchor the first frame to the phone's clock and use the sensor's timestamps for spacing after that. As long as the link stays up, the H10 will keep streaming until I send a stop or the battery runs out. Gadgetbridge sends a stop on every connect in case the previous session died mid-stream. An idle strap just replies `ALREADY_IN_STATE`.

## Saving it and checking the trace

I followed the maintainer's advice on the [design issue I opened first](https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/7312). The raw microvolts go into per-vendor tables exactly as the sensor sends them. The provider converts to millivolts when it feeds the chart.

One row per sample would mean about 470k rows an hour. I store a second at a time, 130 int32s per chunk, on a dedicated writer thread so the Bluetooth callback never waits on the database lock. The detail view loads a whole record into memory, which hadn't been a problem upstream with 30-second watch ECGs. I roll over to a new record every hour.

For the first recording I exported the CSV from my phone and found the R peaks offline. The H10 had been sending RR intervals over the ordinary heart rate characteristic the whole time, so I could compare the spacing between the peaks I'd decoded with Polar's own measurements of the same beats.

```
R peaks 83, median R amplitude 1.04 mV
ECG RR:   mean 688 ms (87.2 bpm), RMSSD 16.8 ms
strap RR: mean 687 ms (87.4 bpm), RMSSD 14.5 ms
```

The mean intervals came out a millisecond apart. The R waves were right around the 1 mV I'd expect from a normal lead. I could see my breathing in the RR plot as a slow wave every 4 to 5 seconds, as I'd expect at rest.

Claude Code did most of the typing on [pull request #7448](https://codeberg.org/Freeyourgadget/Gadgetbridge/pulls/7448). I ran five separate review passes based on how the maintainers review changes, tested every revision on my strap and read every line before I put it up. I disclosed that in the commits as the project asks.

Gadgetbridge displays what the device reports and derives nothing. It won't classify a rhythm or tell me my sleep was “poor.” I already like having the raw samples there for whatever analysis I want to run. Recording works without the internet, and if Amazfit or Polar shuts down, I can keep using the straps and reading my history.

The server copy is next. Gadgetbridge can export its database to a folder on a schedule, and Syncthing will carry that folder to my server. From there I want the export in Postgres, a morning summary from the assistant I already talk to on Buzz, and long enough history to line sleep up against training and food. Upstream, I'd like to give the detail view a window onto the samples so I can drop the hourly rollover and open a whole night's ECG as one recording. Two hundred dollars and two straps has turned out to be a lot of data.