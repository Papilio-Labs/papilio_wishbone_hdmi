// Hardware test for papilio_wishbone_hdmi on the Papilio RetroCade.
// FPGA: tests/hw/fpga (register block slot 0, HDMI on the extended tier at 0x2000).
// SPI pins: GPIO 1 (CLK), 2 (MOSI), 3 (CS), 4 (MISO). Never use GPIO 10-13.
//
// Part 1 checks the registers of all three video modes through the bridge (the framebuffer is write-only, so it is checked by the picture).
// Part 2 shows each mode for SHOW_MS and prints "SHOW:<name>" so a capture script can grab the screen
// (tests/hw/capture_modes.py); it then starts over. The esp32_cli build (-DENABLE_PAPILIO_OS) skips part 2
// and runs the Papilio OS command line instead (hdmi tutorial, hdmi status, ...).
#include <Arduino.h>
#include <SPI.h>
#include <WishboneSPI.h>
#include <PapilioHdmi.h>
#include <PapilioHdmiOS.h>

#define SPI_CLK   1
#define SPI_MOSI  2
#define SPI_CS    3
#define SPI_MISO  4
#define SHOW_MS   7000

SPIClass fpgaSPI;
PapilioHdmi hdmi(PAPILIO_HDMI_BASE_ADDR);
#ifdef ENABLE_PAPILIO_OS
PapilioHdmiOS hdmiOs(&hdmi);
#endif

static uint32_t gPass = 0, gFail = 0;

static void check(const char* what, uint32_t got, uint32_t want) {
  if (got == want) {
    gPass++;
  } else {
    gFail++;
    Serial.printf("[FAIL] %s: got 0x%02lX want 0x%02lX\n", what, (unsigned long)got, (unsigned long)want);
  }
}

static void runRegisters() {
  gPass = gFail = 0;
  // Mode register and the three modes
  hdmi.setPattern(0);
  check("mode after setPattern", hdmi.getVideoMode(), VIDEO_MODE_TEST_PATTERN);
  for (uint8_t p = 0; p < 3; p++) {
    hdmi.setPattern(p);
    char n[32]; snprintf(n, sizeof(n), "pattern %u readback", p);
    check(n, hdmi.getPattern(), p);
  }
  hdmi.enableTextMode();
  check("text mode selected", hdmi.getVideoMode(), VIDEO_MODE_TEXT);
  hdmi.enableFramebuffer();
  check("framebuffer mode selected", hdmi.getVideoMode(), VIDEO_MODE_FRAMEBUFFER);
  hdmi.setPattern(1);
  hdmi.disableTextMode();
  check("back to test pattern", hdmi.getVideoMode(), VIDEO_MODE_TEST_PATTERN);

  // Text mode: cursor registers
  hdmi.enableTextMode();
  hdmi.clearScreen();
  hdmi.setCursor(12, 5);
  check("cursor x", hdmi.getCursorX(), 12);
  check("cursor y", hdmi.getCursorY(), 5);
  hdmi.setCursor(79, 25);
  check("cursor x max", hdmi.getCursorX(), 79);
  check("cursor y max", hdmi.getCursorY(), 25);
  hdmi.setCursor(0, 0);
  hdmi.print("AB");
  check("cursor advances", hdmi.getCursorX(), 2);

  // Framebuffer is write-only on the bus (reads return 0): check the writes do not disturb the mode.
  // The picture itself is checked by the capture (SHOW:framebuffer).
  hdmi.enableFramebuffer();
  hdmi.clearFramebuffer(0x00);
  hdmi.setPixel(0, 0, 0xE0);
  hdmi.setPixel(159, 119, 0x1C);
  hdmi.fillRect(10, 10, 4, 4, 0xFF);
  check("still framebuffer mode after pixel writes", hdmi.getVideoMode(), VIDEO_MODE_FRAMEBUFFER);
  hdmi.setPattern(2);
  check("setPattern leaves framebuffer mode", hdmi.getVideoMode(), VIDEO_MODE_TEST_PATTERN);
  check("pattern after leaving framebuffer", hdmi.getPattern(), 2);
  hdmi.enableTextMode();
  hdmi.setPattern(0);
  check("setPattern leaves text mode", hdmi.getVideoMode(), VIDEO_MODE_TEST_PATTERN);

  Serial.printf("papilio_wishbone_hdmi hw: passed=%lu failed=%lu\n", (unsigned long)gPass, (unsigned long)gFail);
  Serial.println(gFail == 0 ? "RESULT: PASS" : "RESULT: FAIL");
}

static void showModes() {
  Serial.println("SHOW:test-pattern-bars");
  hdmi.setPattern(0); delay(SHOW_MS);
  Serial.println("SHOW:test-pattern-grid");
  hdmi.setPattern(1); delay(SHOW_MS);
  Serial.println("SHOW:test-pattern-gray");
  hdmi.setPattern(2); delay(SHOW_MS);

  Serial.println("SHOW:text");
  hdmi.enableTextMode();
  hdmi.clearScreen();
  hdmi.setTextColor(HDMI_COLOR_YELLOW, HDMI_COLOR_BLUE);
  hdmi.setCursor(0, 0);
  hdmi.println(" papilio_wishbone_hdmi - text mode 80x26 ");
  hdmi.setTextColor(HDMI_COLOR_WHITE, HDMI_COLOR_BLACK);
  hdmi.setCursor(0, 2);
  hdmi.println("Colours:");
  for (uint8_t c = 0; c < 16; c++) { hdmi.setTextColor(c, HDMI_COLOR_BLACK); hdmi.writeChar('#'); }
  hdmi.setTextColor(HDMI_COLOR_LIGHT_GREEN, HDMI_COLOR_BLACK);
  hdmi.setCursor(0, 25);
  hdmi.print("last row (25)");
  delay(SHOW_MS);

  Serial.println("SHOW:text-full");
  // Every one of the 80 x 26 cells: all printable characters cycle across the screen,
  // a different colour on each row, so no glyph falls back to the solid block
  hdmi.enableTextMode();
  hdmi.clearScreen();
  for (uint8_t y = 0; y < 26; y++) {
    hdmi.setCursor(0, y);
    hdmi.setTextColor(1 + (y % 15), HDMI_COLOR_BLACK);
    for (uint8_t x = 0; x < 80; x++) hdmi.writeChar((char)(33 + (x + y * 80) % 94));
  }
  delay(SHOW_MS);

  Serial.println("SHOW:framebuffer");
  hdmi.enableFramebuffer();
  hdmi.drawColorBars();
  hdmi.fillRect(40, 30, 80, 60, 0x1C);
  hdmi.fillRect(60, 45, 40, 30, 0xE0);
  delay(SHOW_MS);

  Serial.println("SHOW:framebuffer-window");
  // The peripheral owns 0x2000-0x9FFF. Writes elsewhere in the extended tier must not reach the
  // framebuffer: 0xA100 would alias onto pixel (0,0) if they did. Pixel (1,0) is written in the window.
  hdmi.enableFramebuffer();
  hdmi.clearFramebuffer(0x00);
  ::wishboneWrite8(0xA100, 0xFF);
  ::wishboneWrite8(0xE100, 0xFF);
  hdmi.setPixel(1, 0, 0xE0);
  hdmi.fillRect(0, 10, 160, 4, 0x1C);
  delay(SHOW_MS);

  Serial.println("SHOW:framebuffer-full");
  // The whole 160 x 120 area: eight vertical bands, a one pixel white frame on all four edges,
  // and a 6 x 6 square in each corner
  hdmi.enableFramebuffer();
  for (uint8_t b = 0; b < 8; b++) hdmi.fillRect(b * 20, 0, 20, 120, (uint8_t)(b * 0x25 + 0x20));
  hdmi.fillRect(0, 0, 160, 1, 0xFF);
  hdmi.fillRect(0, 119, 160, 1, 0xFF);
  hdmi.fillRect(0, 0, 1, 120, 0xFF);
  hdmi.fillRect(159, 0, 1, 120, 0xFF);
  hdmi.fillRect(1, 1, 6, 6, 0xE0);
  hdmi.fillRect(153, 1, 6, 6, 0x1C);
  hdmi.fillRect(1, 113, 6, 6, 0x03);
  hdmi.fillRect(153, 113, 6, 6, 0x00);
  delay(SHOW_MS);
}

void setup() {
  Serial.begin(115200);
  delay(1000);
  Serial.println("\n=== papilio_wishbone_hdmi hardware test ===");
  fpgaSPI.begin(SPI_CLK, SPI_MISO, SPI_MOSI, SPI_CS);
  wishboneInit(&fpgaSPI, SPI_CS);
  hdmi.begin();
  runRegisters();
#ifdef ENABLE_PAPILIO_OS
  PapilioOS.begin();      // interactive build: the hdmi commands over serial, no automatic cycle
#endif
}

void loop() {
#ifdef ENABLE_PAPILIO_OS
  PapilioOS.handle();
#else
  showModes();
  runRegisters();
#endif
}
