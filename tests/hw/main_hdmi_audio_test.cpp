// Hardware test for the HDMI audio path. FPGA: examples/HdmiAudioTone/fpga (1 kHz tone, ENABLE_AUDIO = 1).
// SPI pins: GPIO 1 (CLK), 2 (MOSI), 3 (CS), 4 (MISO). Never use GPIO 10-13.
//
// Checks the audio registers through the bridge and prints [PASS]/[FAIL] lines and RESULT:, then plays the tone and
// mutes it in turns, with "AUDIO:tone" / "AUDIO:mute" lines so check_audio.py knows what the capture device should
// hear. With -DENABLE_PAPILIO_OS (esp32_audio_cli) it runs the command line after the checks instead.
#include <Arduino.h>
#include <SPI.h>
#include <WishboneSPI.h>
#include <PapilioHdmi.h>
#include <PapilioHdmiOS.h>

SPIClass fpgaSPI;
PapilioHdmi hdmi(PAPILIO_HDMI_BASE_ADDR);
#ifdef ENABLE_PAPILIO_OS
PapilioHdmiOS hdmiOs(&hdmi);
#endif

static uint32_t gPass = 0, gFail = 0;

static void check(const char* what, bool ok, long got) {
  if (ok) gPass++; else gFail++;
  Serial.printf("[%s] %s (%ld)\n", ok ? "PASS" : "FAIL", what, got);
}

static uint32_t samplesPerSecond() {
  uint32_t t0 = micros(), c0 = hdmi.getAudioStatus().samples;
  delay(2000);
  uint32_t t1 = micros(), c1 = hdmi.getAudioStatus().samples;
  return (uint32_t)((uint64_t)(c1 - c0) * 1000000ULL / (t1 - t0));
}

// Highest sample seen. Reads are at random intervals, because the tone repeats every 1 ms. The register is updated once
// per packet of 4 samples, so it only shows every 4th of the tone's 48 steps: 8231, 8161 or 7951 at the crest,
// depending on where the tone started.
static int32_t peak() {
  int32_t p = 0;
  for (int i = 0; i < 1000; i++) { PapilioHdmiAudioStatus s = hdmi.getAudioStatus(); p = max(p, (int32_t)abs(s.lastLeft)); delayMicroseconds(esp_random() % 1000); }
  return p;
}

static void runChecks() {
  gPass = gFail = 0;
  check("audio is built in", hdmi.hasAudio(), 0);
  hdmi.setPattern(1);
  hdmi.setAudioMute(false);
  check("mute register leaves the video mode alone", hdmi.getVideoMode() == VIDEO_MODE_TEST_PATTERN, hdmi.getVideoMode());
  delay(100);
  PapilioHdmiAudioStatus s = hdmi.getAudioStatus();
  check("samples are being sent", s.active, s.samples);
  check("not muted", !s.muted, s.muted);
  uint32_t rate = samplesPerSecond();
  check("48000 samples per second", rate > 47900 && rate < 48100, rate);
  int32_t p = peak();
  check("tone peak 8231, 8161 or 7951 (-12 dBFS)", p == 8231 || p == 8161 || p == 7951, p);
  check("mute accepted", hdmi.setAudioMute(true), 0);
  delay(100);
  s = hdmi.getAudioStatus();
  check("muted flag", s.muted, s.muted);
  check("still sending when muted", s.active, s.active);
  p = peak();
  check("silent samples when muted", p == 0, p);
  rate = samplesPerSecond();
  check("48000 samples per second when muted", rate > 47900 && rate < 48100, rate);
  hdmi.setAudioMute(false);
  Serial.printf("papilio_wishbone_hdmi audio hw: passed=%lu failed=%lu\n", (unsigned long)gPass, (unsigned long)gFail);
  Serial.println(gFail == 0 ? "RESULT: PASS" : "RESULT: FAIL");
}

void setup() {
  Serial.begin(115200);
  delay(1000);
  Serial.println("\n=== papilio_wishbone_hdmi audio hardware test ===");
  fpgaSPI.begin(1, 4, 2, 3);
  wishboneInit(&fpgaSPI, 3);
  hdmi.begin();
  runChecks();
#ifdef ENABLE_PAPILIO_OS
  PapilioOS.begin();
#endif
}

void loop() {
#ifdef ENABLE_PAPILIO_OS
  PapilioOS.handle();
#else
  hdmi.setAudioMute(false);
  Serial.println("AUDIO:tone");
  delay(8000);
  hdmi.setAudioMute(true);
  Serial.println("AUDIO:mute");
  delay(8000);
  runChecks();
#endif
}
