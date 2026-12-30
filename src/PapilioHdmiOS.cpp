// PapilioHdmiOS.cpp - CLI plugin implementation for papilio_wishbone_hdmi

#include "PapilioHdmiOS.h"
#include <stdlib.h>

#ifdef ENABLE_PAPILIO_OS

PapilioHdmiOS* PapilioHdmiOS::_instance = nullptr;

// Parse a whole token as a decimal or 0x-hex number and check the range. Rejects "12abc", "" and
// out-of-range values instead of truncating them to 8 bits.
static bool parseRange(const char* token, long lo, long hi, long& out) {
    if (!token || !*token) return false;
    char* end = nullptr;
    long v = strtol(token, &end, 0);
    if (end == token || *end != '\0' || v < lo || v > hi) return false;
    out = v;
    return true;
}

PapilioHdmiOS::PapilioHdmiOS(PapilioHdmi* device) : _device(device) {
    _instance = this;
    registerCommands();
}

void PapilioHdmiOS::registerCommands() {
    static const PapilioArgSpec patternArg[] = {{"n", PAPILIO_ARG_INT, true, "0=bars 1=grid 2=gray 3=text mode"}};
    static const PapilioArgSpec textArg[]    = {{"message", PAPILIO_ARG_STRING, true, "Text to write (rest of the line)"}};
    static const PapilioArgSpec colorArgs[]  = {
        {"fg", PAPILIO_ARG_INT, true, "Foreground colour 0-15"},
        {"bg", PAPILIO_ARG_INT, false, "Background colour 0-15"},
    };
    static const PapilioArgSpec cursorArgs[] = {
        {"x", PAPILIO_ARG_INT, true, "Column 0-79"},
        {"y", PAPILIO_ARG_INT, true, "Row 0-25"},
    };
    static const PapilioArgSpec fbArg[] = {{"sub", PAPILIO_ARG_STRING, false, "bars | clear [c] | pixel x y c | fill x y w h c"}};
    PapilioOS.registerCommand("hdmi", "tutorial", handleTutorial, "Interactive HDMI tutorial");
    PapilioOS.registerCommand("hdmi", "help",     handleHelp,     "Show all hdmi commands", nullptr, 0, true);
    PapilioOS.registerCommand("hdmi", "status",   handleStatus,   "Show HDMI device status", nullptr, 0, true);
    PapilioOS.registerCommand("hdmi", "pattern",  handlePattern,  "Set test pattern (0=bars, 1=grid, 2=gray, 3=text): hdmi pattern 1", patternArg, 1, false);
    PapilioOS.registerCommand("hdmi", "text",     handleText,     "Write text in text mode: hdmi text Hello", textArg, 1, false);
    PapilioOS.registerCommand("hdmi", "clear",    handleClear,    "Clear screen in text mode", nullptr, 0, false);
    PapilioOS.registerCommand("hdmi", "color",    handleColor,    "Set text colors (fg [bg] 0-15): hdmi color 15 0", colorArgs, 2, false);
    PapilioOS.registerCommand("hdmi", "cursor",   handleCursor,   "Set cursor position (x y): hdmi cursor 10 5", cursorArgs, 2, false);
    static const PapilioArgSpec muteArg[] = {{"state", PAPILIO_ARG_STRING, false, "on (default) or off"}};
    PapilioOS.registerCommand("hdmi", "audio",    handleAudio,    "Show HDMI audio status", nullptr, 0, true);
    PapilioOS.registerCommand("hdmi", "mute",     handleMute,     "Mute HDMI audio: hdmi mute [on|off]", muteArg, 1, false);
    PapilioOS.registerCommand("hdmi", "fb",       handleFb,       "Framebuffer mode: hdmi fb [clear|pixel|fill|bars]", fbArg, 1, false);
    // Interactive tutorial: for people only, never listed or run in machine mode (papilio_os 0.4.0)
    PapilioOS.setHidden("hdmi", "tutorial");
}

// ===========================================================================
// Tutorial (non-blocking: Papilio OS runs one step per Enter, loop() keeps going)
// ===========================================================================

void PapilioHdmiOS::handleTutorial(int argc, char** argv) {
    static const PapilioTutorialStep steps[] = {
        {"Check HDMI device status", "hdmi status"},
        {"Show color bars test pattern", "hdmi pattern 0"},
        {"Switch to grid test pattern", "hdmi pattern 1"},
        {"Switch to grayscale gradient pattern", "hdmi pattern 2"},
        {"Switch to text mode", "hdmi pattern 3"},
        {"Clear the screen", "hdmi clear"},
        {"Set text to white on light blue background (fg=15, bg=9)", "hdmi color 15 9"},
        {"Write a message to the screen", "hdmi text Hello from Papilio!"},
        {"Move cursor to row 2", "hdmi cursor 0 2"},
        {"Write a second line", "hdmi text This is text mode!"},
        {"Switch to framebuffer mode and draw color bars (160x120 RGB332)", "hdmi fb bars"},
        {"Fill a red rectangle in the top-left corner", "hdmi fb fill 0 0 40 30 0xE0"}
    };
    PapilioOS.startTutorial("HDMI tutorial", steps, sizeof(steps) / sizeof(steps[0]),
                            "Run 'hdmi help' for the full command list.");
}

// ===========================================================================
// Help
// ===========================================================================

void PapilioHdmiOS::handleHelp(int argc, char** argv) {
    PapilioOS.out().println("\nHDMI Commands:");
    PapilioOS.out().println("  hdmi tutorial              - Interactive tutorial");
    PapilioOS.out().println("  hdmi status                - Show device status");
    PapilioOS.out().println("  hdmi pattern <n>           - Test pattern (0=bars, 1=grid, 2=gray)");
    PapilioOS.out().println("  hdmi text <message>        - Write text in text mode");
    PapilioOS.out().println("  hdmi clear                 - Clear screen in text mode");
    PapilioOS.out().println("  hdmi color <fg> [bg]       - Set text colors (0-15)");
    PapilioOS.out().println("  hdmi cursor <x> <y>        - Set cursor position (0-79, 0-25)");
    PapilioOS.out().println("  hdmi fb                    - Enter framebuffer mode");
    PapilioOS.out().println("  hdmi fb bars               - Draw color-bar demo");
    PapilioOS.out().println("  hdmi fb clear [color]      - Clear framebuffer (color: RGB332 hex, default 0x00)");
    PapilioOS.out().println("  hdmi fb pixel <x> <y> <c> - Set pixel (x:0-159, y:0-119, c: RGB332)");
    PapilioOS.out().println("  hdmi fb fill <x> <y> <w> <h> <c> - Fill rectangle");
    PapilioOS.out().println("  hdmi audio                 - Audio status (gateware with ENABLE_AUDIO = 1)");
    PapilioOS.out().println("  hdmi mute [on|off]         - Mute the HDMI audio (silent samples)");
    PapilioOS.out().println("\nColor values (0-15):");
    PapilioOS.out().println("  0=Black  1=Blue    2=Green  3=Cyan");
    PapilioOS.out().println("  4=Red    5=Magenta 6=Brown  7=Lt.Gray");
    PapilioOS.out().println("  8=Dk.Gray 9=Lt.Blue 10=Lt.Green 11=Lt.Cyan");
    PapilioOS.out().println("  12=Lt.Red 13=Lt.Magenta 14=Yellow 15=White");
    PapilioOS.out().println("\nRGB332 color byte: bits [7:5]=R(0-7) [4:2]=G(0-7) [1:0]=B(0-3)");
    PapilioOS.out().println("  0xE0=Red  0x1C=Green  0x03=Blue  0xFF=White  0x00=Black");
    PapilioOS.out().println("\nVideo modes: 'hdmi pattern 3' = text, 'hdmi fb' = framebuffer");
}

// ===========================================================================
// Status
// ===========================================================================

void PapilioHdmiOS::handleStatus(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }

    PapilioHdmi* hdmi = _instance->_device;

    PapilioOS.out().println("\nHDMI Device Status:");
    PapilioOS.out().println("  Resolution: 1280x720 @ 60Hz (720p)");

    uint8_t mode = hdmi->getVideoMode();
    const char* modeStr =
        (mode == 0) ? "test-pattern" :
        (mode == 1) ? "text" :
        (mode == 2) ? "framebuffer" : "unknown";
    PapilioOS.out().printf("  Video mode: %d (%s)\n", mode, modeStr);

    if (mode == 0 || mode == VIDEO_MODE_TEST_PATTERN) {
        uint8_t pattern = hdmi->getPattern();
        const char* patStr =
            (pattern == 0) ? "color bars" :
            (pattern == 1) ? "grid" :
            (pattern == 2) ? "grayscale" : "unknown";
        PapilioOS.out().printf("  Test pattern: %d (%s)\n", pattern, patStr);
    }

    uint8_t status = hdmi->getVideoStatus();
    PapilioOS.out().printf("  Firmware version: 0x%02X\n", status);

    if (mode == 1) {
        PapilioOS.out().printf("  Cursor: (%d, %d)\n",
                      hdmi->getCursorX(), hdmi->getCursorY());
    }
}

// ===========================================================================
// Pattern
// ===========================================================================

void PapilioHdmiOS::handlePattern(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }

    if (argc < 2) {
        PapilioOS.out().println("Usage: hdmi pattern <n>  (0=color bars, 1=grid, 2=grayscale, 3=text mode)");
        return;
    }

    long patternArg;
    if (!parseRange(argv[1], 0, 3, patternArg)) {
        PapilioOS.out().println("Error: pattern must be 0-3 (3=text mode)");
        return;
    }
    uint8_t pattern = (uint8_t)patternArg;
    PapilioHdmi* hdmi = _instance->_device;

    if (pattern == 3) {
        // Pattern 3 = text mode
        hdmi->enableTextMode();
        PapilioOS.out().println("Text mode enabled");
    } else if (pattern > 2) {
        PapilioOS.out().println("Error: pattern must be 0-3 (3=text mode)");
        return;
    } else {
        if (hdmi->getVideoMode() == VIDEO_MODE_TEXT) {
            hdmi->disableTextMode();
        }
        hdmi->setPattern(pattern);
        const char* names[] = { "color bars", "grid", "grayscale" };
        PapilioOS.out().printf("Pattern set to %d (%s)\n", pattern, names[pattern]);
    }
}

// ===========================================================================
// Text
// ===========================================================================

void PapilioHdmiOS::handleText(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }

    if (argc < 2) {
        PapilioOS.out().println("Usage: hdmi text <message>");
        return;
    }

    PapilioHdmi* hdmi = _instance->_device;

    // Enable text mode if not already active
    if (hdmi->getVideoMode() != VIDEO_MODE_TEXT) {
        hdmi->enableTextMode();
    }

    // Concatenate all remaining arguments as the message
    String msg = "";
    for (int i = 1; i < argc; i++) {
        if (i > 1) msg += " ";
        msg += argv[i];
    }

    hdmi->println(msg.c_str());
    PapilioOS.out().printf("Wrote: \"%s\"\n", msg.c_str());
}

// ===========================================================================
// Clear
// ===========================================================================

void PapilioHdmiOS::handleClear(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }

    PapilioHdmi* hdmi = _instance->_device;

    if (hdmi->getVideoMode() != VIDEO_MODE_TEXT) {
        hdmi->enableTextMode();
    }

    hdmi->clearScreen();
    PapilioOS.out().println("Screen cleared");
}

// ===========================================================================
// Color
// ===========================================================================

void PapilioHdmiOS::handleColor(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }

    if (argc < 2) {
        PapilioOS.out().println("Usage: hdmi color <fg> [bg]  (0-15)");
        return;
    }

    long fgArg, bgArg = 0;
    if (!parseRange(argv[1], 0, 15, fgArg) || (argc >= 3 && !parseRange(argv[2], 0, 15, bgArg))) {
        PapilioOS.out().println("Error: color values must be 0-15");
        return;
    }
    uint8_t fg = (uint8_t)fgArg;
    uint8_t bg = (uint8_t)bgArg;

    _instance->_device->setTextColor(fg, bg);
    PapilioOS.out().printf("Text color set: fg=%d, bg=%d\n", fg, bg);
}

// ===========================================================================
// Cursor
// ===========================================================================

void PapilioHdmiOS::handleCursor(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }

    if (argc < 3) {
        PapilioOS.out().println("Usage: hdmi cursor <x> <y>  (x: 0-79, y: 0-25)");
        return;
    }

    long xArg, yArg;
    if (!parseRange(argv[1], 0, 79, xArg) || !parseRange(argv[2], 0, 25, yArg)) {
        PapilioOS.out().println("Error: cursor x must be 0-79, y must be 0-25");
        return;
    }
    uint8_t x = (uint8_t)xArg;
    uint8_t y = (uint8_t)yArg;

    _instance->_device->setCursor(x, y);
    PapilioOS.out().printf("Cursor set to (%d, %d)\n", x, y);
}

// ===========================================================================
// Framebuffer
// ===========================================================================

void PapilioHdmiOS::handleFb(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }

    PapilioHdmi* hdmi = _instance->_device;

    // No subcommand: just switch to framebuffer mode
    if (argc < 2) {
        hdmi->enableFramebuffer();
        PapilioOS.out().println("Framebuffer mode enabled (160x120 RGB332)");
        return;
    }

    const char* sub = argv[1];

    // --- bars ---
    if (strcmp(sub, "bars") == 0) {
        hdmi->enableFramebuffer();
        PapilioOS.out().print("Drawing color bars...");
        hdmi->drawColorBars();
        PapilioOS.out().println(" done");
        return;
    }

    // --- clear [color] ---
    if (strcmp(sub, "clear") == 0) {
        long colorArg = 0;
        if (argc >= 3 && !parseRange(argv[2], 0, 255, colorArg)) {
            PapilioOS.out().println("Error: color must be 0-255 (RGB332, e.g. 0xE0)");
            return;
        }
        uint8_t color = (uint8_t)colorArg;
        hdmi->enableFramebuffer();
        PapilioOS.out().printf("Clearing framebuffer with color 0x%02X...", color);
        hdmi->clearFramebuffer(color);
        PapilioOS.out().println(" done");
        return;
    }

    // --- pixel <x> <y> <color> ---
    if (strcmp(sub, "pixel") == 0) {
        if (argc < 5) {
            PapilioOS.out().println("Usage: hdmi fb pixel <x> <y> <color>  (x:0-159, y:0-119, color: RGB332 e.g. 0xE0)");
            return;
        }
        long xArg, yArg, cArg;
        if (!parseRange(argv[2], 0, 159, xArg) || !parseRange(argv[3], 0, 119, yArg)) {
            PapilioOS.out().println("Error: x must be 0-159, y must be 0-119");
            return;
        }
        if (!parseRange(argv[4], 0, 255, cArg)) {
            PapilioOS.out().println("Error: color must be 0-255 (RGB332, e.g. 0xE0)");
            return;
        }
        uint8_t x = (uint8_t)xArg, y = (uint8_t)yArg, c = (uint8_t)cArg;
        hdmi->setPixel(x, y, c);
        PapilioOS.out().printf("Pixel (%d,%d) = 0x%02X\n", x, y, c);
        return;
    }

    // --- fill <x> <y> <w> <h> <color> ---
    if (strcmp(sub, "fill") == 0) {
        if (argc < 7) {
            PapilioOS.out().println("Usage: hdmi fb fill <x> <y> <w> <h> <color>  (color: RGB332 e.g. 0x1C)");
            return;
        }
        long xArg, yArg, wArg, hArg, cArg;
        if (!parseRange(argv[2], 0, 159, xArg) || !parseRange(argv[3], 0, 119, yArg) ||
            !parseRange(argv[4], 0, 160, wArg) || !parseRange(argv[5], 0, 120, hArg)) {
            PapilioOS.out().println("Error: x 0-159, y 0-119, w 0-160, h 0-120");
            return;
        }
        if (!parseRange(argv[6], 0, 255, cArg)) {
            PapilioOS.out().println("Error: color must be 0-255 (RGB332, e.g. 0x1C)");
            return;
        }
        uint8_t x = (uint8_t)xArg, y = (uint8_t)yArg, w = (uint8_t)wArg, h = (uint8_t)hArg, c = (uint8_t)cArg;
        PapilioOS.out().printf("Filling rect (%d,%d) %dx%d color 0x%02X...", x, y, w, h, c);
        hdmi->fillRect(x, y, w, h, c);
        PapilioOS.out().println(" done");
        return;
    }

    PapilioOS.out().println("Unknown fb subcommand. Options: bars, clear, pixel, fill");
    PapilioOS.out().println("Run 'hdmi help' for usage.");
}

// ===========================================================================
// Audio
// ===========================================================================

void PapilioHdmiOS::handleAudio(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }
    PapilioHdmiAudioStatus s = _instance->_device->getAudioStatus();
    if (!s.builtIn) {
        PapilioOS.out().println("HDMI audio: not in this gateware (build papilio_hdmi_wb with ENABLE_AUDIO = 1)");
        return;
    }
    PapilioOS.out().println("\nHDMI Audio Status:");
    PapilioOS.out().println("  Format: 48 kHz, 16-bit stereo");
    PapilioOS.out().printf("  Sending: %s\n", s.active ? "yes" : "no (no samples arrive)");
    PapilioOS.out().printf("  Muted: %s\n", s.muted ? "yes" : "no");
    PapilioOS.out().printf("  Samples sent: %lu\n", (unsigned long)s.samples);
    PapilioOS.out().printf("  Last sample: L %d, R %d\n", s.lastLeft, s.lastRight);
}

void PapilioHdmiOS::handleMute(int argc, char** argv) {
    if (!_instance || !_instance->_device) {
        PapilioOS.out().println("Error: HDMI device not initialized");
        return;
    }
    bool mute = true;
    if (argc >= 2) {
        if (strcmp(argv[1], "off") == 0) mute = false;
        else if (strcmp(argv[1], "on") != 0) {
            PapilioOS.out().println("Usage: hdmi mute [on|off]");
            return;
        }
    }
    if (!_instance->_device->setAudioMute(mute)) {
        PapilioOS.out().println("Error: no HDMI audio in this gateware (build papilio_hdmi_wb with ENABLE_AUDIO = 1)");
        return;
    }
    PapilioOS.out().println(mute ? "HDMI audio muted" : "HDMI audio on");
}

#endif // ENABLE_PAPILIO_OS
