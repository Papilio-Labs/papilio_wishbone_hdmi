// PapilioHdmi.h - Standard Papilio facade for HDMIController
// Provides the standard Papilio<Name> interface for new code.
// Existing code using HDMIController directly continues to work unchanged.

#ifndef PAPILIO_HDMI_H
#define PAPILIO_HDMI_H

#include <Arduino.h>
#include "HDMIController.h"

// Standard Papilio Library interface for HDMI video output.
// Wraps HDMIController to provide the canonical Papilio<Name> entry point.
//
// Usage:
//   PapilioHdmi hdmi(PAPILIO_HDMI_BASE_ADDR);  // on the shared bus (0x2000)
//   PapilioHdmi hdmi;                          // legacy: own SPI, device at address 0
//   hdmi.begin();
//   hdmi.setPattern(1);          // grid pattern
//   hdmi.enableTextMode();
//   hdmi.print("Hello, Papilio!");
//
// For backward compatibility, HDMIController is still available directly.

// Where papilio_hdmi_wb sits on the shared bus (extended tier).
// The window is 32 KB: 0x2000-0x9FFF. The large tier (SDRAM/DDR, 0x01_0000 and up) is not touched.
#define PAPILIO_HDMI_BASE_ADDR 0x2000

// Audio registers (gateware built with ENABLE_AUDIO = 1; offsets in the HDMI window)
#define PAPILIO_HDMI_REG_AUDIO_CTRL    0x0004  // bit 0: mute
#define PAPILIO_HDMI_REG_AUDIO_STATUS  0x0005  // bit 7: built in, bit 1: samples being sent, bit 0: muted
#define PAPILIO_HDMI_REG_AUDIO_COUNT   0x0006  // 32 bits, low byte first; reading it freezes 0x0006-0x000D
#define PAPILIO_HDMI_REG_AUDIO_LAST    0x000A  // left, right: 16 bits each, low byte first

// What the HDMI audio path is doing (see PapilioHdmi::getAudioStatus)
struct PapilioHdmiAudioStatus {
    bool     builtIn;       // gateware was built with ENABLE_AUDIO = 1; all other fields are 0 without it
    bool     active;        // audio samples are being sent to the monitor
    bool     muted;         // silent samples are sent
    uint32_t samples;       // stereo samples sent since reset (48000 per second, wraps after about 24 hours)
    int16_t  lastLeft;      // last sample sent (0 when muted), updated every 4 samples
    int16_t  lastRight;
};

class PapilioHdmi {
public:
    // Construct with the bus base address: PAPILIO_HDMI_BASE_ADDR (0x2000) when the gateware
    // uses papilio_hdmi_wb, or the default 0x0000 for the legacy dedicated-SPI mode.
    // SPI must be initialized before calling begin()
    PapilioHdmi(uint16_t baseAddress = 0x0000);

    // Initialize HDMI controller; returns true on success
    bool begin();

    // -------------------------------------------------------------------------
    // Video mode control
    // -------------------------------------------------------------------------

    // Set test pattern (0=color bars, 1=grid, 2=grayscale)
    void setPattern(uint8_t pattern);
    uint8_t getPattern();

    // Enable text mode (pattern 3 / VIDEO_MODE_TEXT)
    void enableTextMode();

    // Disable text mode (return to color bars)
    void disableTextMode();

    // -------------------------------------------------------------------------
    // Text mode API
    // -------------------------------------------------------------------------

    // Clear screen and reset cursor to (0, 0)
    void clearScreen();

    // Set cursor position (x: 0-79, y: 0-25)
    void setCursor(uint8_t x, uint8_t y);

    // Set text colors (foreground and background, see HDMI_COLOR_* constants)
    void setTextColor(uint8_t fg, uint8_t bg);

    // Print a C-string at the current cursor position (auto-advance)
    void print(const char* str);

    // Print a C-string followed by newline
    void println(const char* str);

    // Write a single character at the current cursor position
    void writeChar(char c);

    // Get current cursor X position
    uint8_t getCursorX();

    // Get current cursor Y position
    uint8_t getCursorY();

    // -------------------------------------------------------------------------
    // Status
    // -------------------------------------------------------------------------

    // Get current video mode (0=test-pattern, 1=text, 2=framebuffer)
    uint8_t getVideoMode();

    // Get status byte from FPGA gateware (version etc.)
    uint8_t getVideoStatus();

    // Wait for FPGA to be ready (timeout in ms; returns true if ready)
    bool waitForFPGA(unsigned long timeoutMs = 5000);

    // -------------------------------------------------------------------------
    // Framebuffer mode API (160x120 RGB332)
    // -------------------------------------------------------------------------

    // Switch to framebuffer video mode
    void enableFramebuffer();

    // Fill entire framebuffer with a single RGB332 color (default black)
    void clearFramebuffer(uint8_t color = 0x00);

    // Set a single pixel (x: 0-159, y: 0-119, color: RGB332)
    void setPixel(uint8_t x, uint8_t y, uint8_t color);

    // Fill a rectangle with a color (x/y/w/h in pixels)
    void fillRect(uint8_t x, uint8_t y, uint8_t w, uint8_t h, uint8_t color);

    // Draw built-in color-bar demo pattern into the framebuffer
    void drawColorBars();

    // Convert r(0-7), g(0-7), b(0-3) to RGB332 byte
    static uint8_t rgb332(uint8_t r, uint8_t g, uint8_t b) {
        return HDMIController::rgb332(r, g, b);
    }

    // -------------------------------------------------------------------------
    // Audio over HDMI (gateware built with ENABLE_AUDIO = 1)
    // -------------------------------------------------------------------------

    // True when the loaded gateware sends audio
    bool hasAudio();

    // Mute sends silent samples, so the monitor does not lose the audio signal.
    // Returns false (and changes nothing) when the gateware has no audio.
    bool setAudioMute(bool mute);

    // Sample counter, last sample and flags, all from the same moment
    PapilioHdmiAudioStatus getAudioStatus();

    // -------------------------------------------------------------------------
    // RGB LED helpers (also exposed on HDMIController for convenience)
    // -------------------------------------------------------------------------
    void setLEDColor(uint32_t color);
    void setLEDColorRGB(uint8_t red, uint8_t green, uint8_t blue);

    // -------------------------------------------------------------------------
    // Access to underlying controller (for advanced use)
    // -------------------------------------------------------------------------
    HDMIController* controller() { return _ctrl; }

    // -------------------------------------------------------------------------
    // Base address
    // -------------------------------------------------------------------------
    uint16_t getBaseAddress() const { return _baseAddress; }

private:
    uint16_t     _baseAddress;
    HDMIController* _ctrl;
};

#endif // PAPILIO_HDMI_H
