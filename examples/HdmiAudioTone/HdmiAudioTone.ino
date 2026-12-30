/**
 * HdmiAudioTone.ino - sound over HDMI
 *
 * The FPGA design in this folder (fpga/) shows the HDMI picture and plays a 1 kHz test tone in the HDMI audio, so a
 * monitor or TV with speakers plays it. The sketch shows the audio status on screen and mutes the tone for one second
 * out of five.
 *
 * Load the FPGA design first:   cd fpga && pio run -e fpga_oss -t upload
 *
 * With -DENABLE_PAPILIO_OS (and papilio_os in lib_deps) the sketch runs the command line instead:
 *   hdmi audio           - samples sent, last sample, mute state
 *   hdmi mute [on|off]   - silent samples, the monitor keeps the audio signal
 *
 * ESP32 to FPGA SPI: GPIO 1 (CLK), 2 (MOSI), 3 (CS), 4 (MISO). Never use GPIO 10-13.
 *
 * License: MIT
 */

#include <Arduino.h>
#include <SPI.h>
#include <WishboneSPI.h>
#include <PapilioHdmi.h>
#ifdef ENABLE_PAPILIO_OS
#include <PapilioOS.h>
#include <PapilioHdmiOS.h>
#endif

#define SPI_CLK   1
#define SPI_MOSI  2
#define SPI_CS    3
#define SPI_MISO  4

SPIClass fpgaSPI;
PapilioHdmi hdmi(PAPILIO_HDMI_BASE_ADDR);
#ifdef ENABLE_PAPILIO_OS
PapilioHdmiOS hdmiOs(&hdmi);
#endif

void setup() {
    Serial.begin(115200);
    delay(500);
    fpgaSPI.begin(SPI_CLK, SPI_MISO, SPI_MOSI, SPI_CS);
    wishboneInit(&fpgaSPI, SPI_CS);
    hdmi.begin();

    hdmi.enableTextMode();
    hdmi.clearScreen();
    hdmi.setTextColor(HDMI_COLOR_YELLOW, HDMI_COLOR_BLUE);
    hdmi.setCursor(0, 0);
    hdmi.print(" Papilio HDMI audio: 1 kHz test tone ");
    hdmi.setTextColor(HDMI_COLOR_WHITE, HDMI_COLOR_BLACK);

    if (!hdmi.hasAudio()) {
        Serial.println("This gateware has no HDMI audio. Load the design in HdmiAudioTone/fpga.");
        hdmi.setCursor(0, 2);
        hdmi.print("No HDMI audio in this gateware");
    }
#ifdef ENABLE_PAPILIO_OS
    PapilioOS.begin();
#endif
}

void loop() {
#ifdef ENABLE_PAPILIO_OS
    PapilioOS.handle();
#else
    static uint8_t second = 0;
    hdmi.setAudioMute(second % 5 == 4);
    delay(1000);
    second++;

    PapilioHdmiAudioStatus s = hdmi.getAudioStatus();
    if (!s.builtIn) return;
    char line[64];
    snprintf(line, sizeof(line), "samples %10lu  last %6d %6d  %s", (unsigned long)s.samples, s.lastLeft, s.lastRight,
             s.muted ? "muted  " : "playing");
    Serial.println(line);
    hdmi.setCursor(0, 2);
    hdmi.print(line);
#endif
}
