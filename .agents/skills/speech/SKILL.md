---
name: speech
description: On-device speech to text. Use when changing the model, its download and loading, voice activity detection, long dictation, filler words, languages, or the user's words.
---

# Speech

Speech to text on the Neural Engine.

- NVIDIA Parakeet TDT v3 post-trained by Moondream ("Ultra", `AsrModelVersion.ultra`) through FluidAudio (Core ML): v3's languages and speed, fewer errors in every language FluidAudio measures.
  It detects 25 European languages by itself, writes punctuation and capitals, and keeps filler words.
  Other languages need a fallback model.
- The model downloads on first run while onboarding asks for permissions: in the background, resumable, verified, with real progress.
  It lives in Application Support, and a missing or corrupt model downloads again.
  FluidAudio reports a model's download as the first half of its fraction and compiling as the second: scale the download to fill the bar.
- The first Core ML load compiles for the Neural Engine and is slow.
  Load at launch and keep the model warm, so the first key press finds it ready.
- Trim silence at both ends with voice activity detection, and insert nothing when there is no speech.
  Speech models invent text ("Thank you.") from silence and noise.
  Speech is a window Silero reads at 0.6 or more (`Session.speechThreshold`): it reads speech near 1.0 even 35 dB down, and noise at 0.33 or less (white noise at -50 dB).
  At 0.3 (Handy's value, on 32 ms frames, not Tony's 256 ms windows), 30 LibriSpeech clips, clean, 35 dB down, in room noise, and with a soft first or last word, came out within one word in 712 either way, and room noise cost one draft at key up: 0.6 keeps its margin above noise.
- Dictation transcribes in the background while the user still speaks: the first pause after ten seconds of talk closes a segment, so key up only transcribes what came after the last one, after a sentence or five minutes of talk.
  A pause is two quiet voice activity windows, half a second; one is a breath, often mid-sentence.
  Parakeet hears each segment alone and ends it as a sentence, so short segments cost words: cutting at each breath after five seconds made 16% more word errors in English than 30 s segments, and ten seconds to a pause made none more.
  Ten seconds also keeps a segment within the model's one 15 s window, which costs about the same at any length up to it.
  With no pause by about 14 s (`Session.forceAfter`), the segment closes at its quietest window past ten seconds, so it and the two seconds after it still fit that window.
  Past it, FluidAudio cut the clip in speech itself: of 329 LibriSpeech clips over 13 s, 46 lost their end mark and 12 had a period mid-sentence ("in tune. and"), against 7 and 2 with the forced cut.
  At each breath, the rest of the segment is drafted, and when the user lets go without saying more, the draft is the text: key up took 2 ms (median) against 58 ms for five-second segments.
  The draft covers the same windows key up would, so it changes no word.
  Every 0.45 s of speech (`Session.draftEvery`), the rest is drafted too, one draft at a time, for the HUD's caption (ADR 0019): `Session.preview` is the closed segments and the latest draft.
  Reuse a draft at key up only when its speech is the speech key up would transcribe, so the caption never changes the text.
  A closed segment updates the preview only when nobody spoke after its cut; otherwise the next draft shows both.
  Shown alone, it dropped the words said after the pause, and a draft already waiting on it was taken for stale, so they stayed gone until key up.
  Cut inside a pause where there is one: Grip learned that Parakeet drops words cut at a chunk edge and degrades past a few minutes of audio (`native/src/transcript.rs` in Grip).
  People pause to think mid-sentence, and a segment heard alone ends in a period and the next starts with a capital: "like fire. And forget", "So For example".
  So Parakeet hears two seconds on each side of a cut, and each side writes only the words that start on its side (`Segments.words`).
  The cut is at the start of the pause: Parakeet times the word after a pause up to 100 ms early, and a cut in the middle of the pause wrote that word on both sides or on neither.
  A forced cut is in speech, and the two sides timed the word at it up to 100 ms apart, so it came out on both sides or on neither ("a a vivacity", "that him upon").
  So the segment before a cut also hands on the words it heard after it, and where those line up with the segment after, two words later on either side, `Segments.join` drops the doubled words or brings back the lost ones.
  Without that, 303 forced cuts cost 15 doubled and 8 lost words; with it, word errors fell below FluidAudio's own cuts (1.93% against 1.95%).
  A segment closes once those two seconds after its cut are in; key up before that hears the segment and the rest as one clip.
  The context shrinks to keep each clip within the model's 15 s window: past it, FluidAudio cuts the clip again, in speech.
  A clip that ends where the speech does gets half a second of silence after it (`Session.silence`).
  FluidAudio decodes the last frame again once the audio ends, where the period often comes, and with speech in that frame the decoder went on with the sentence itself: "of the moment, and the other thing", at confidence 0.02 to 0.09.
  Turning that pass off lost the end mark of 34 in 200 clips; the silence instead took lost end marks from 10 to 1 and invented endings from 2 to 0 on 529 LibriSpeech-PC clips, with fewer word errors too.
  Parakeet often starts a sentence at a cut even when it hears two seconds before it ("wyślij mi Proszę"), so the word after a cut takes its case from the segment before it, which heard it mid-clip (`Segments.join`).
  Check changes there on real speech fed in real time (`Tony --transcribe <files> -realtime YES`) with release builds, against references with punctuation: LibriSpeech test-clean with LibriSpeech-PC, and FLEURS for Polish.
  Also check dictations with thinking pauses mid-sentence (`say` with `[[slnc 800]]` between words), scored with capitals and punctuation: word error rate alone misses these.
  Join clips into dictations at one loudness: FLEURS speakers range down to -69 dB, and the voice activity detection misses a quiet speaker right after a loud one.
- Parakeet writes `<unk>` for what it can't spell, such as quotes and brackets: it comes out (`Cleanup.dropUnknown`).
- Parakeet picks its language per clip by itself: short clips can come out in the wrong alphabet (Polish "Tak." as "Так."), and where the audio is unclear (noise, a far mic) it drifts into another language of the same alphabet (FLEURS Polish under pink noise came out with Czech "pořád", Hungarian "részünk", and whole Lithuanian sentences).
  The user's languages, by default the Mac's languages and the first language of each keyboard, keep its tokens to their letters: Tony passes them to `AsrManager.transcribe(_:decoderState:languages:)`, which our FluidAudio fork adds (ADR 0010).
  A token passes when it is in the letters of any of them, ASCII always included, so Polish keeps "deploy" and drops "ř", Polish with Ukrainian keeps both alphabets, and French alone also keeps English words out.
  It can't tell languages apart that share letters, and it can't make a drifted word right: the words were wrong either way, now in the user's letters.
- Parakeet hears one language per clip, and reports none.
  When the user switches language mid-dictation, it garbles one language or drops it ("Can you send me the report, do końca dnia" came out Polish only).
  Where part of a clip comes out unsure or wordless, each run is transcribed on its own (`Segments.languages`), and kept only if Parakeet is sure of it.
  Check changes with mixed clips: `say -v Samantha` for English and `say -v Zosia` for Polish, joined with ffmpeg.
- Filler words (um, uh, and each language's equivalents) come out by default.
- The user's words (names, brands, jargon) get their spelling where Parakeet mishears them.
  Parakeet can't bias its decoding, so a second model, Parakeet CTC 110M (~100 MB, downloaded once there are words), hears the same audio alongside it, and a word replaces Parakeet's text only where Parakeet was unsure of it, it is spelled alike, and the audio fits it better.
  A wrong swap costs more trust than a miss: keep FluidAudio's acoustic rescue off (it swapped "rolled it back" for Wojtek), keep the boost low, and leave an inflected form standing ("na Mokotowie" is Mokotów in Polish).
  The word model's opinion alone over-fires: its score is an average per token, so a boost of 3 lets a word win that is 20 times less likely in every token, and it hears English only ("group" became Grip, "Szymon" Szymeo).
  So only a word Parakeet was unsure of can change (`Words.sure`): it is sure of the words it knows and unsure of the names it doesn't, and a word with letters the word model can't spell ("grypę") is never judged.
  Only the word's own tokens count: Parakeet is often unsure of the period after a word it knows.
  The two overlap: Parakeet wrote one of the user's names a vowel off at 0.94, and 6% of real words sit between 0.9 and 0.99 ("grid" at 0.95, next to the user's Grip).
  So a word that no spelling dictionary of the user's languages knows can change too (`Words.isWord`), in every variant of each language (plain "en" lacks "practised"), and a language with no dictionary on the Mac knows every word, so it never swaps more.
  Parakeet also hears rare names right ("Toledans", "Fitzooth"), so such a word changes only where the word model prefers the user's word with no boost.
  With the boost, decoys swapped 9 names in the test sets (4 before the dictionary); without it, 3, and that name came out right 5 times in 6 (4 before).
  FluidAudio scores the written word with the punctuation after it ("Zimeo,"): scored bare, the margins moved both ways, the decoys' too, so it stays.
  Check changes there with decoys: user's words one vowel off the words in the test sets, which must change no text.
  FluidAudio's own CTC path leaves the model input uninitialized, and NaNs there make the model deaf, and it copies values through NSNumber (90 ms a call), so `Words` runs the two Core ML models itself.
  Check changes with `Tony --transcribe <file> -words '(Szymon, Supabase)'` on sentences with the words and without them, in English and Polish, with words spelled close to them ("group" for Grip, "Szymon" for Szymeo).

Done when a sentence in any supported language lands correct, punctuated, and instant, and silence or a cough inserts nothing.
