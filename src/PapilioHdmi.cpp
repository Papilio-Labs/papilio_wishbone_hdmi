// PapilioHdmi.cpp - Standard Papilio facade for HDMIController

#include "PapilioHdmi.h"

PapilioHdmi::PapilioHdmi(uint16_t baseAddress)
    : _baseAddress(baseAddress), _ctrl(nullptr)
{
    if (baseAddress != 0x0000) {
        // Shared-bus mode: route through global WishboneSPI at given base address
        _ctrl = new HDMIController(baseAddress);
    } else {
        // Legacy dedicated SPI mode
        _ctrl = new HDMIController();
    }
}

bool PapilioHdmi::begin() {
    if (!_ctrl) return false;
    _ctrl->begin();
    return true;
}

// ---------------------------------------------------------------------------
// Video mode control
// ---------------------------------------------------------------------------

void PapilioHdmi::setPattern(uint8_t pattern) {
    if (!_ctrl) return;
    // Leave text or framebuffer mode first, otherwise the pattern is selected but not shown
    if (_ctrl->getVideoMode() != VIDEO_MODE_TEST_PATTERN) _ctrl->setVideoMode(VIDEO_MODE_TEST_PATTERN);
    _ctrl->setVideoPattern(pattern);
}

uint8_t PapilioHdmi::getPattern() {
    if (!_ctrl) return 0;
    return _ctrl->getVideoPattern();
}

void PapilioHdmi::enableTextMode() {
    if (_ctrl) _ctrl->enableTextMode();
}

void PapilioHdmi::disableTextMode() {
    if (_ctrl) _ctrl->disableTextMode();
}

// ---------------------------------------------------------------------------
// Text mode API
// ---------------------------------------------------------------------------

void PapilioHdmi::clearScreen() {
    if (_ctrl) _ctrl->clearScreen();
}

void PapilioHdmi::setCursor(uint8_t x, uint8_t y) {
    if (_ctrl) _ctrl->setCursor(x, y);
}

void PapilioHdmi::setTextColor(uint8_t fg, uint8_t bg) {
    if (_ctrl) _ctrl->setTextColor(fg, bg);
}

void PapilioHdmi::print(const char* str) {
    if (_ctrl) _ctrl->print(str);
}

void PapilioHdmi::println(const char* str) {
    if (_ctrl) _ctrl->println(str);
}

void PapilioHdmi::writeChar(char c) {
    if (_ctrl) _ctrl->writeChar(c);
}

uint8_t PapilioHdmi::getCursorX() {
    if (!_ctrl) return 0;
    return _ctrl->getCursorX();
}

uint8_t PapilioHdmi::getCursorY() {
    if (!_ctrl) return 0;
    return _ctrl->getCursorY();
}

// ---------------------------------------------------------------------------
// Framebuffer mode API
// ---------------------------------------------------------------------------

void PapilioHdmi::enableFramebuffer() {
    if (_ctrl) _ctrl->enableFramebuffer();
}

void PapilioHdmi::clearFramebuffer(uint8_t color) {
    if (_ctrl) _ctrl->clearFramebuffer(color);
}

void PapilioHdmi::setPixel(uint8_t x, uint8_t y, uint8_t color) {
    if (_ctrl) _ctrl->setPixel(x, y, color);
}

void PapilioHdmi::fillRect(uint8_t x, uint8_t y, uint8_t w, uint8_t h, uint8_t color) {
    if (_ctrl) _ctrl->fillRect(x, y, w, h, color);
}

void PapilioHdmi::drawColorBars() {
    if (_ctrl) _ctrl->drawColorBars();
}

// ---------------------------------------------------------------------------
// Status
// ---------------------------------------------------------------------------

uint8_t PapilioHdmi::getVideoMode() {
    if (!_ctrl) return 0;
    return _ctrl->getVideoMode();
}

uint8_t PapilioHdmi::getVideoStatus() {
    if (!_ctrl) return 0;
    return _ctrl->getVideoStatus();
}

bool PapilioHdmi::waitForFPGA(unsigned long timeoutMs) {
    if (!_ctrl) return false;
    return _ctrl->waitForFPGA(timeoutMs);
}

// ---------------------------------------------------------------------------
// Audio over HDMI
// ---------------------------------------------------------------------------

bool PapilioHdmi::hasAudio() {
    // Without audio this address reads the mode register (0-3), so bit 7 is 0
    return _ctrl && (_ctrl->wishboneRead8(PAPILIO_HDMI_REG_AUDIO_STATUS) & 0x80);
}

bool PapilioHdmi::setAudioMute(bool mute) {
    // Without audio a write here would change the video mode: check first
    if (!hasAudio()) return false;
    _ctrl->wishboneWrite8(PAPILIO_HDMI_REG_AUDIO_CTRL, mute ? 1 : 0);
    return true;
}

PapilioHdmiAudioStatus PapilioHdmi::getAudioStatus() {
    PapilioHdmiAudioStatus s = {};
    if (!_ctrl) return s;
    uint8_t flags = _ctrl->wishboneRead8(PAPILIO_HDMI_REG_AUDIO_STATUS);
    if (!(flags & 0x80)) return s;
    s.builtIn = true;
    s.active  = flags & 0x02;
    s.muted   = flags & 0x01;
    // The first read (0x0006) freezes the other seven bytes
    uint8_t b[8];
    for (uint8_t i = 0; i < 8; i++) b[i] = _ctrl->wishboneRead8(PAPILIO_HDMI_REG_AUDIO_COUNT + i);
    s.samples   = (uint32_t)b[0] | (uint32_t)b[1] << 8 | (uint32_t)b[2] << 16 | (uint32_t)b[3] << 24;
    s.lastLeft  = (int16_t)(b[4] | b[5] << 8);
    s.lastRight = (int16_t)(b[6] | b[7] << 8);
    return s;
}

// ---------------------------------------------------------------------------
// RGB LED helpers
// ---------------------------------------------------------------------------

void PapilioHdmi::setLEDColor(uint32_t color) {
    if (_ctrl) _ctrl->setLEDColor(color);
}

void PapilioHdmi::setLEDColorRGB(uint8_t red, uint8_t green, uint8_t blue) {
    if (_ctrl) _ctrl->setLEDColorRGB(red, green, blue);
}
