// Build: C++17.  MSVC: cl /std:c++17 /EHsc pong_crank_edition.cpp
#define NOMINMAX
#include <Windows.h>
#include <gl/GL.h>
#include <mmsystem.h>
#include <cmath>
#include <cstdlib>
#include <ctime>
#include <chrono>
#include <thread>
#include <mutex>
#include <condition_variable>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <cctype>
#include <string>
#include <vector>
#include <deque>
#include <algorithm>
#include <fstream>

#pragma comment(lib, "opengl32.lib")
#pragma comment(lib, "winmm.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "user32.lib")

const int WIN_W = 960, WIN_H = 680, WIN_SCORE = 5;
const float ARENA_W = 24.0f, ARENA_H = 15.0f;
const float HALF_W = ARENA_W * 0.5f, HALF_H = ARENA_H * 0.5f;
const float PADDLE_W = 0.6f, PADDLE_H = 3.2f, BALL = 0.65f;
const float PLAYER_X = -HALF_W + 1.2f, AI_X = HALF_W - 1.2f;
const int MAX_CRANK = 11;

struct Particle { float x, y, z, vx, vy, vz, life, maxLife, size, r, g, b; };
struct Ring { float x, y, age, r, g, b, scale; };

std::vector<Particle> particles;
std::vector<Ring> rings;
std::deque<std::pair<float, float>> trail;

float playerY, aiY, playerVel, aiVel, ballX, ballY, velX, velY, curve, spin;
float shake, hitStop, slowMo, serveTimer, punch, screenFlash, squash;
float playerFlash, aiFlash, railFlash, crank, overdrive, aiError, clockT;
float bannerTime, targetX, targetY, targetTimer;
float flashR, flashG, flashB;
int playerScore, aiScore, rally, bestRally;
bool targetLive, smashBall, megaArmed, megaBall;
std::atomic<bool> isRunning{ true };
std::string banner;
float bannerAge;
bool bannerLanded;
float playerTilt, aiTilt;
HDC hdc;
float fireworkTimer;
void playSound(int freq, int ms);
struct Popup { float x, y, age; std::string s; };
std::vector<Popup> popups;
long long points, bestPoints;
int streak;
bool newRecord, paused, pWasDown, started;
float shownCrank, shownPoints, bounceYou, bounceAi;

// --- Audio: in-memory WAV tones on one worker thread ---
// Low-latency mixer: sounds overlap instead of waiting in a queue
class AudioEngine {
    static const int RATE = 44100, BUFFERS = 4, SAMPLES = 441;      // 10 ms per buffer
    struct Voice { int freq, pos, len; };                           // pos < 0 means not started yet
    std::mutex mtx_;
    std::vector<Voice> voices_;
    std::atomic<bool> stop_{ false };
    HWAVEOUT out_ = NULL;
    HANDLE event_ = NULL;
    WAVEHDR hdr_[BUFFERS] = {};
    short data_[BUFFERS][SAMPLES] = {};
    std::thread worker_;

    void fill(short* dst) {
        std::lock_guard<std::mutex> lk(mtx_);
        for (int i = 0; i < SAMPLES; i++) {
            float mix = 0;
            for (auto& v : voices_) {
                if (v.pos >= 0 && v.pos < v.len) {
                    float env = std::min(1.0f, std::min(v.pos / 90.0f, (v.len - v.pos) / 400.0f));
                    mix += std::sin(v.pos * 6.2831853f * v.freq / RATE) * env * 6000.0f;
                }
                v.pos++;
            }
            dst[i] = (short)std::clamp(mix, -32000.0f, 32000.0f);
        }
        voices_.erase(std::remove_if(voices_.begin(), voices_.end(),
            [](const Voice& v) { return v.pos >= v.len; }), voices_.end());
    }
    void run() {
        SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);
        while (!stop_) {
            for (int b = 0; b < BUFFERS; b++)
                if (hdr_[b].dwFlags & WHDR_DONE) {
                    fill(data_[b]);
                    waveOutWrite(out_, &hdr_[b], sizeof(WAVEHDR));
                }
            WaitForSingleObject(event_, 10);
        }
    }
public:
    AudioEngine() {
        WAVEFORMATEX f = { WAVE_FORMAT_PCM, 1, RATE, RATE * 2, 2, 16, 0 };
        event_ = CreateEventW(NULL, FALSE, FALSE, NULL);
        if (waveOutOpen(&out_, WAVE_MAPPER, &f, (DWORD_PTR)event_, 0, CALLBACK_EVENT) != MMSYSERR_NOERROR) return;
        for (int b = 0; b < BUFFERS; b++) {
            hdr_[b].lpData = (LPSTR)data_[b];
            hdr_[b].dwBufferLength = SAMPLES * sizeof(short);
            waveOutPrepareHeader(out_, &hdr_[b], sizeof(WAVEHDR));
            hdr_[b].dwFlags |= WHDR_DONE;
        }
        worker_ = std::thread(&AudioEngine::run, this);
    }
    ~AudioEngine() {
        stop_ = true;
        if (worker_.joinable()) worker_.join();
        if (out_) {
            waveOutReset(out_);
            for (int b = 0; b < BUFFERS; b++) waveOutUnprepareHeader(out_, &hdr_[b], sizeof(WAVEHDR));
            waveOutClose(out_);
        }
        CloseHandle(event_);
    }
    void enqueue(int freq, int ms, int delayMs = 0) {
        std::lock_guard<std::mutex> lk(mtx_);
        if (voices_.size() >= 16) voices_.erase(voices_.begin());
        voices_.push_back({ freq, -delayMs * RATE / 1000, ms * RATE / 1000 });
    }
};
AudioEngine* gAudio = nullptr;

void playSound(int freq, int ms) {
    if (gAudio && isRunning) gAudio->enqueue(freq, ms);
}
void jingle(const std::vector<int>& notes, int ms) {
    if (!gAudio || !isRunning) return;
    for (size_t i = 0; i < notes.size(); i++) gAudio->enqueue(notes[i], ms, (int)i * ms);
}

// --- Noise for the sky ---
float noise2(int x, int y) {
    uint32_t h = (uint32_t)x * 374761393u + (uint32_t)y * 668265263u;
    h = (h ^ (h >> 13)) * 1274126177u;
    return ((h ^ (h >> 16)) & 1023u) / 1023.0f;
}
float smoothNoise(float x, float y) {
    int ix = (int)std::floor(x), iy = (int)std::floor(y);
    float fx = x - ix, fy = y - iy;
    fx = fx * fx * (3 - 2 * fx);
    fy = fy * fy * (3 - 2 * fy);
    float a = noise2(ix, iy) + (noise2(ix + 1, iy) - noise2(ix, iy)) * fx;
    float b = noise2(ix, iy + 1) + (noise2(ix + 1, iy + 1) - noise2(ix, iy + 1)) * fx;
    return a + (b - a) * fy;
}

void addPoints(long long n, float x, float y) {
    points += n;
    popups.push_back({ x, y, 0, "+" + std::to_string(n) });
    if (points > bestPoints) {
        bestPoints = points;
        if (!newRecord) { newRecord = true; playSound(1760, 120); }
    }
}
void saveBest() { std::ofstream("pong_best.txt") << bestPoints; }

int level() { return (int)crank; }
float paddleH(bool) { return PADDLE_H; }
void hue(float t, float& r, float& g, float& b) {
    r = 0.5f + 0.5f * std::sin(t);
    g = 0.5f + 0.5f * std::sin(t + 2.094f);
    b = 0.5f + 0.5f * std::sin(t + 4.188f);
}

float rnd(float a, float b) { return a + (b - a) * (rand() / (float)RAND_MAX); }
bool keyDown(int k) { return (GetAsyncKeyState(k) & 0x8000) != 0; }

void say(const std::string& s, float t = 1.1f) { bannerAge = 0; bannerLanded = false; banner = s; bannerTime = t; }
void flash(float r, float g, float b, float a) { flashR = r; flashG = g; flashB = b; screenFlash = std::min(a, 0.05f); }

void burst(float x, float y, float r, float g, float b, int count, float power) {
    count = (count + 2) / 3;                 // a third of the sparks
    count = std::min(count, std::max(0, 1200 - (int)particles.size()));
    for (int i = 0; i < count; i++) {
        float a = rnd(0, 6.283f), s = rnd(3, 13) * power, life = rnd(0.25f, 0.7f);
        particles.push_back({ x, y, 0, std::cos(a) * s, std::sin(a) * s, rnd(2, 9) * power,
            life, life, rnd(0.09f, 0.22f), r, g, b });
    }
}
void ring(float x, float y, float r, float g, float b, float scale) {
    rings.push_back({ x, y, 0, r, g, b, scale });
}

void addCrank(float amount) {
    int before = level();
    crank = std::min((float)MAX_CRANK, crank + amount);
    if (level() == before) return;
    ring(PLAYER_X, playerY, 1.0f, 0.7f, 0.1f, 1.0f + level() * 0.3f);
    if (level() == MAX_CRANK) {
        overdrive = 1;
        say("CRANK 11!  PRESS SPACE!", 2.5f);
        flash(1.0f, 1.0f, 1.0f, 0.85f);
        shake = 1.4f;
        hitStop = 0.25f;
        jingle({ 523, 659, 784, 1046, 1318, 1568, 2093 }, 55);
    }
    else {
        if (before < 4 && level() >= 4) say("CRANK: POWER SHOTS!", 1.3f);
        else if (before < 8 && level() >= 8) say("CRANK: CURVE SHOTS!", 1.3f);
        else say("CRANK " + std::to_string(level()) + "!", 0.8f);
        playSound(500 + level() * 110, 70);
    }
}

void resetBall(int dir) {
    ballX = ballY = curve = 0;
    velX = dir * 12.5f;
    velY = rnd(-5.0f, 5.0f);
    rally = 0;
    smashBall = megaArmed = megaBall = false;
    serveTimer = 1.2f;
    trail.clear();
}

void newMatch() {
    playerScore = aiScore = bestRally = 0;
    points = 0;
    shownPoints = 0;
    newRecord = false;
    popups.clear();
    playerY = aiY = crank = overdrive = targetLive = fireworkTimer = 0;
    targetTimer = 5.0f;
    particles.clear();
    rings.clear();
    resetBall(-1);
    say("FIRST TO GET 5 SCORE WINS!", 2.0f);
}

void paddleHit(bool isPlayer) {
    float py = isPlayer ? playerY : aiY;
    float h = paddleH(isPlayer);
    float offset = std::clamp((ballY - py) / (h * 0.5f), -1.0f, 1.0f);
    float speed = std::min(std::abs(velX) * 1.035f, 20.0f + level() * 0.8f);
    smashBall = false;
    if (!isPlayer) megaBall = false;
    rally++;
    bestRally = std::max(bestRally, rally);

    velY = offset * 13.0f;
    curve = (isPlayer ? playerVel : aiVel) * 0.55f;   // moving paddle bends the ball
    shake = std::max(shake, 0.2f + level() * 0.04f);
    hitStop = 0.035f;
    punch = 0.6f;
    squash = 1.0f;

    if (isPlayer) {
        ballX = PLAYER_X + (PADDLE_W + BALL) * 0.5f;
        playerFlash = 1.0f;
        bool edge = std::abs(offset) > 0.7f;
        bool clutch = std::abs(offset) > 0.88f;
        addCrank(edge ? 1.2f : 0.8f);
        addPoints(10LL * rally * (1 + level()) * (clutch ? 3 : 1),
            WIN_W * 0.2f, WIN_H * 0.5f + ballY * 20.0f);
        if (clutch) {
            slowMo = 0.45f;
            punch = 1.5f;
            say("CLUTCH SAVE!  x3", 1.0f);
            jingle({ 1200, 1600 }, 50);
        }
        if (edge && level() < MAX_CRANK) say("EDGE SHOT! CRANK " + std::to_string(level()), 0.7f);
        velX = speed;
        if (level() >= 4) {                  // power shot
            velX = std::min(speed * 1.3f, 34.0f);
            smashBall = true;
        }
        if (level() >= 8) curve = playerVel * 1.6f;   // curve shot
        if (megaArmed) {                     // one huge shot, aimed away from the CPU
            megaArmed = false;
            megaBall = smashBall = true;
            velX = 42.0f;
            velY = aiY > 0 ? -12.0f : 12.0f;
            curve = 0;
            crank = overdrive = 0;
            hitStop = 0.18f;
            slowMo = 0.35f;
            shake = 1.2f;
            say("MEGA SMASH!!!", 1.4f);
            for (int k = 1; k <= 3; k++) ring(ballX, ballY, 1.0f, 0.35f * k, 0.05f, 1.2f * k);
            burst(ballX, ballY, 1.0f, 0.6f, 0.1f, 240, 2.2f);
            jingle({ 180, 130, 90 }, 70);
        }
    }
    else {
        ballX = AI_X - (PADDLE_W + BALL) * 0.5f;
        aiFlash = 1.0f;
        velX = -speed;
        aiError = rnd(-1.0f, 1.0f) * (1.0f + rally * 0.025f);
    }
    float r = isPlayer ? 0.3f : 1.0f, g = isPlayer ? 1.0f : 0.3f, b = isPlayer ? 0.55f : 0.45f;
    burst(ballX, ballY, r, g, b, 22 + level() * 10, 1.0f + level() * 0.09f);
    ring(ballX, ballY, r, g, b, 1.0f + level() * 0.12f);
    playSound(std::min(440 + rally * 55, 1800), 40);   // pitch climbs with the rally
    const char* words[] = { "POW!", "BAM!", "WHAM!", "BONK!", "ZAP!" };
    popups.push_back({ WIN_W * (isPlayer ? 0.26f : 0.74f), WIN_H * 0.45f + ballY * 20.0f, 0, words[rand() % 5] });
    if (rally % 5 == 0) say("RALLY x" + std::to_string(rally) + "!");
}

void score(bool playerPoint) {
    float x = playerPoint ? HALF_W : -HALF_W;
    float r = playerPoint ? 0.25f : 1.0f, g = playerPoint ? 1.0f : 0.25f, b = 0.45f;
    (playerPoint ? playerScore : aiScore)++;
    (playerPoint ? bounceYou : bounceAi) = 1.0f;
    burst(x, ballY, r, g, b, 120, 1.7f);
    ring(x, ballY, r, g, b, 3.5f);
    flash(r, g, b, 0.45f);
    shake = 0.9f;
    slowMo = 0.6f;
    if (playerPoint) addPoints(500LL * (1 + level()) * (1 + streak), WIN_W * 0.75f, WIN_H * 0.5f);
    overdrive = 0;
    crank = std::floor(crank * (playerPoint ? 0.7f : 0.4f));
    say(playerPoint ? "GOAL!" : "OUCH!", 1.2f);
    if (playerPoint && megaBall) {
        say("MEGA GOAL!!!", 1.6f);
        for (int k = 1; k <= 4; k++) ring(x, ballY, 1.0f, 0.25f * k, 0.1f, 1.5f * k);
        burst(x, ballY, 1.0f, 0.8f, 0.2f, 360, 2.4f);
        shake = 1.4f;
        slowMo = 1.0f;
    }
    jingle(playerPoint ? std::vector<int>{ 660, 880, 1100 } : std::vector<int>{ 300, 200 }, 90);
    resetBall(playerPoint ? -1 : 1);
    if (playerScore >= WIN_SCORE || aiScore >= WIN_SCORE) {
        streak = playerScore >= WIN_SCORE ? streak + 1 : 0;
        saveBest();
        serveTimer = 0;
        overdrive = 0;
        jingle(playerScore >= WIN_SCORE ? std::vector<int>{ 523, 659, 784, 1046 }
        : std::vector<int>{ 400, 300, 220 }, 160);
    }
}

void update(float dt) {
    bool over = playerScore >= WIN_SCORE || aiScore >= WIN_SCORE;
    float h = paddleH(true);
    float limit = HALF_H - 0.4f - h * 0.5f;
    float old = playerY;
    float move = 0;
    if (keyDown('W') || keyDown(VK_UP)) move += 1;
    if (keyDown('S') || keyDown(VK_DOWN)) move -= 1;
    playerY = std::clamp(playerY + move * (15.0f + level() * 0.7f) * dt, -limit, limit);
    playerVel = (playerY - old) / dt;

    if (over) {
        if (keyDown('R')) newMatch();
        return;
    }
    if (overdrive > 0 && (fireworkTimer -= dt) <= 0) {
        float x = rnd(-HALF_W, HALF_W), y = rnd(-HALF_H, HALF_H), r, g, b;
        hue(rnd(0, 6.283f), r, g, b);
        burst(x, y, r, g, b, 45, 1.4f);
        ring(x, y, r, g, b, 1.5f);
        fireworkTimer = 1.0f;
    }

    if (keyDown(VK_SPACE) && level() >= MAX_CRANK && !megaArmed) {
        megaArmed = true;
        say("MEGA SMASH READY!", 1.2f);
        jingle({ 880, 1320, 1760 }, 55);
    }
    if (smashBall) burst(ballX, ballY, 1.0f, megaBall ? 0.2f : 0.55f, 0.05f, 3, 0.3f);   // flames

    float aiSpeed = megaBall ? 5.0f : std::min(13.5f, 11.8f + std::min(streak, 5) * 0.3f);
    float aiLimit = HALF_H - 0.4f - paddleH(false) * 0.5f;
    float target = velX > 0 ? ballY + aiError : 0.0f;
    old = aiY;
    aiY = std::clamp(aiY + std::clamp(target - aiY, -aiSpeed * dt, aiSpeed * dt), -aiLimit, aiLimit);
    aiVel = (aiY - old) / dt;

    if (serveTimer > 0) { serveTimer -= dt; return; }

    // Gold target: hit it for a big crank boost
    targetTimer -= dt;
    if (targetTimer <= 0) {
        targetLive = !targetLive;
        targetX = rnd(-4.0f, 4.0f);
        targetY = rnd(-4.5f, 4.5f);
        targetTimer = targetLive ? 6.0f : rnd(3.0f, 6.0f);
    }

    // Substeps stop fast smashes passing through paddles
    for (int step = 0; step < 4; step++) {
        float s = dt / 4;
        velY += curve * s;
        curve *= 1.0f - 1.2f * s;
        ballX += velX * s;
        ballY += velY * s;
        float maxY = HALF_H - 0.4f - BALL * 0.5f;
        if (std::abs(ballY) >= maxY) {
            ballY = std::clamp(ballY, -maxY, maxY);
            velY = -velY;
            curve = 0;
            railFlash = squash = 1.0f;
            shake = std::max(shake, 0.14f);
            burst(ballX, ballY, 0.5f, 0.8f, 1.0f, 10, 0.7f);
            playSound(320, 25);
        }
        float reach = (PADDLE_W + BALL) * 0.5f;
        if (velX < 0 && std::abs(ballX - PLAYER_X) <= reach && std::abs(ballY - playerY) <= (h + BALL) * 0.5f)
            paddleHit(true);
        if (velX > 0 && std::abs(ballX - AI_X) <= reach && std::abs(ballY - aiY) <= (paddleH(false) + BALL) * 0.5f)
            paddleHit(false);
        if (targetLive && std::abs(ballX - targetX) < 0.9f && std::abs(ballY - targetY) < 0.9f) {
            targetLive = false;
            targetTimer = rnd(4.0f, 7.0f);
            addCrank(2.0f);
            burst(targetX, targetY, 1.0f, 0.85f, 0.1f, 50, 1.3f);
            ring(targetX, targetY, 1.0f, 0.85f, 0.1f, 2.0f);
            say("BONUS CRANK!", 0.8f);
            playSound(1500, 80);
        }
        if (ballX < -HALF_W) { score(false); return; }
        if (ballX > HALF_W) { score(true); return; }
    }
    spin += (260.0f + std::abs(velX) * 14.0f) * dt;
    trail.push_front({ ballX, ballY });
    while (trail.size() > (megaBall ? 80u : 10u + level())) trail.pop_back();
}

void drawBox(float cx, float cy, float cz, float w, float h, float d, float r, float g, float b) {
    float x0 = cx - w / 2, x1 = cx + w / 2, y0 = cy - h / 2, y1 = cy + h / 2, z0 = cz - d / 2, z1 = cz + d / 2;
    const float v[6][12] = {
        { x0,y0,z1, x1,y0,z1, x1,y1,z1, x0,y1,z1 }, { x1,y0,z0, x0,y0,z0, x0,y1,z0, x1,y1,z0 },
        { x0,y1,z1, x1,y1,z1, x1,y1,z0, x0,y1,z0 }, { x0,y0,z0, x1,y0,z0, x1,y0,z1, x0,y0,z1 },
        { x1,y0,z1, x1,y0,z0, x1,y1,z0, x1,y1,z1 }, { x0,y0,z0, x0,y0,z1, x0,y1,z1, x0,y1,z0 } };
    const float shade[6] = { 1.0f, 0.5f, 1.0f, 0.5f, 0.72f, 0.72f };
    glBegin(GL_QUADS);
    for (int f = 0; f < 6; f++) {
        glColor3f(r * shade[f], g * shade[f], b * shade[f]);
        for (int i = 0; i < 12; i += 3) glVertex3fv(&v[f][i]);
    }
    glEnd();
}

void toonBox(float x, float y, float z, float w, float h, float d, float r, float g, float b) {
    const float t = 0.18f;
    glEnable(GL_CULL_FACE);
    glCullFace(GL_FRONT);
    drawBox(x, y, z, w + t, h + t, d + t, 0, 0, 0);
    glCullFace(GL_BACK);
    drawBox(x, y, z, w, h, d, r, g, b);
    glDisable(GL_CULL_FACE);
}
void quad(float x, float y, float w, float h, float r, float g, float b, float a) {
    glColor4f(r, g, b, a);
    glBegin(GL_QUADS);
    glVertex2f(x, y); glVertex2f(x + w, y); glVertex2f(x + w, y + h); glVertex2f(x, y + h);
    glEnd();
}

// Calm sky: smooth gradient, slow soft clouds, a few faint stars
void skyVertex(float x, float y, float t, float heat) {
    float n = smoothNoise(x * 0.006f + t * 0.05f, y * 0.01f) * 0.7f
        + smoothNoise(x * 0.015f - t * 0.08f, y * 0.02f) * 0.3f;
    float c = std::clamp((n - 0.4f) * 1.6f, 0.0f, 1.0f), h = y / WIN_H;
    glColor3f(0.05f + heat * 0.10f * (1 - h) + c * 0.07f,
        0.06f + (1 - h) * 0.05f + c * 0.08f,
        0.14f + (1 - h) * 0.10f + c * 0.12f);
    glVertex2f(x, y);
}
void drawSky(float t, float heat) {
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, WIN_W, 0, WIN_H, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_BLEND);
    const float cell = 20.0f;
    glBegin(GL_QUADS);
    for (float y = 0; y < WIN_H; y += cell)
        for (float x = 0; x < WIN_W; x += cell) {
            skyVertex(x, y, t, heat);
            skyVertex(x + cell, y, t, heat);
            skyVertex(x + cell, y + cell, t, heat);
            skyVertex(x, y + cell, t, heat);
        }
    glEnd();
    for (int i = 0; i < 40; i++) {
        float x = std::fmod(noise2(i, 1) * WIN_W + t * 6, (float)WIN_W);
        quad(x, noise2(i, 2) * WIN_H, 2, 2, 0.5f, 0.55f, 0.7f, 1);
    }
}

// Hand-made 5x7 arcade font: each byte is one column, top pixel = lowest bit
const char* GLYPHS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ!+-/?.";
const unsigned char FONT[][5] = {
    {62,81,73,69,62},{0,66,127,64,0},{66,97,81,73,70},{33,65,69,75,49},{24,20,18,127,16},
    {39,69,69,69,57},{60,74,73,73,48},{1,113,9,5,3},{54,73,73,73,54},{6,73,73,41,30},
    {126,17,17,17,126},{127,73,73,73,54},{62,65,65,65,34},{127,65,65,34,28},{127,73,73,73,65},
    {127,9,9,9,1},{62,65,73,73,122},{127,8,8,8,127},{0,65,127,65,0},{32,64,65,63,1},
    {127,8,20,34,65},{127,64,64,64,64},{127,2,12,2,127},{127,4,8,16,127},{62,65,65,65,62},
    {127,9,9,9,6},{62,65,81,33,94},{127,9,25,41,70},{70,73,73,73,49},{1,1,127,1,1},
    {63,64,64,64,63},{31,32,64,32,31},{63,64,56,64,63},{99,20,8,20,99},{7,8,112,8,7},
    {97,81,73,69,67},{0,0,95,0,0},{8,8,62,8,8},{8,8,8,8,8},{32,16,8,4,2},{2,1,81,9,6},{0,96,96,0,0}
};

void textPx(const std::string& s, float cx, float y, float px, float wave, float r, float g, float b) {
    if (s.empty() || px <= 0) return;
    float left = cx - (s.size() * 6 - 1) * px * 0.5f;
    for (int pass = 0; pass < 2; pass++) {                              // hard shadow, then colour
        float off = pass == 0 ? px * 0.7f : 0;
        for (size_t i = 0; i < s.size(); i++) {
            char c = (char)std::toupper((unsigned char)s[i]);
            const char* found = c ? std::strchr(GLYPHS, c) : nullptr;
            if (!found) continue;
            for (int col = 0; col < 5; col++)
                for (int row = 0; row < 7; row++)
                    if (FONT[found - GLYPHS][col] & (1 << row))
                        quad(left + (i * 6 + col) * px + off, y + (6 - row) * px - off + wave * std::sin(bannerAge * 22 - i * 0.7f), px, px,
                            r * pass, g * pass, b * pass, 1);
        }
    }
}

void text(const std::string& s, float cx, float y, bool big, float r, float g, float b) {
    if (s.empty()) return;
    textPx(s, cx, y, std::min(big ? 6.0f : 2.5f, 920.0f / (s.size() * 6)), 0, r, g, b);
}

// Big callout: slams in huge, overshoots, ripples, then snaps shut
void drawBanner() {
    if (bannerTime <= 0 || banner.empty()) return;
    float t = bannerAge, scale = 1.0f;
    if (t < 0.12f) scale = 1.8f - 0.8f * (t / 0.12f) * (t / 0.12f);
    else if (t < 0.30f) scale = 1.0f - 0.22f * std::sin((t - 0.12f) / 0.18f * 3.14159f);
    if (bannerTime < 0.15f) scale *= bannerTime / 0.15f;

    float r = 1.0f, g = 0.9f, b = 0.25f;                                            // default yellow
    auto has = [](const char* w) { return banner.find(w) != std::string::npos; };
    if (has("GOAL")) { r = 0.3f; g = 1.0f; b = 0.5f; }
    else if (has("OUCH")) { r = 1.0f; g = 0.25f; b = 0.3f; }
    else if (has("CLUTCH") || has("EDGE")) { r = 0.3f; g = 0.95f; b = 1.0f; }
    else if (has("CRANK")) { r = 1.0f; g = 0.55f; b = 0.1f; }
    if (t < 0.18f) { r = g = b = 1.0f; }                                            // white-hot on impact

    float px = std::min(4.5f, 900.0f / (banner.size() * 6)) * scale;
    textPx(banner, WIN_W * 0.5f, WIN_H * 0.77f - px * 3.5f, px, 9.0f * std::max(0.0f, 1.0f - t * 2.0f), r, g, b);
}

// Keeps the 960x680 shape at any window size, with black bars on the spare sides
void fitViewport() {
    RECT rc;
    GetClientRect(WindowFromDC(hdc), &rc);
    float k = std::min(rc.right / (float)WIN_W, rc.bottom / (float)WIN_H);
    int w = (int)(WIN_W * k), h = (int)(WIN_H * k);
    glViewport(0, 0, rc.right, rc.bottom);
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glViewport((rc.right - w) / 2, (rc.bottom - h) / 2, w, h);
}

void toggleFullscreen(HWND hwnd) {
    static WINDOWPLACEMENT saved = { sizeof(WINDOWPLACEMENT) };
    DWORD style = GetWindowLongW(hwnd, GWL_STYLE);
    if (style & WS_OVERLAPPEDWINDOW) {
        MONITORINFO mi = { sizeof(mi) };
        if (GetWindowPlacement(hwnd, &saved) &&
            GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTOPRIMARY), &mi)) {
            SetWindowLongW(hwnd, GWL_STYLE, style & ~WS_OVERLAPPEDWINDOW);
            SetWindowPos(hwnd, HWND_TOP, mi.rcMonitor.left, mi.rcMonitor.top,
                mi.rcMonitor.right - mi.rcMonitor.left, mi.rcMonitor.bottom - mi.rcMonitor.top,
                SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
        }
    }
    else {
        SetWindowLongW(hwnd, GWL_STYLE, style | WS_OVERLAPPEDWINDOW);
        SetWindowPlacement(hwnd, &saved);
        SetWindowPos(hwnd, NULL, 0, 0, 0, 0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    }
}

void render() {
    float heat = crank / MAX_CRANK;
    bool od = overdrive > 0;
    float pulse = 0.5f + 0.5f * std::sin(clockT * 3.0f);
    fitViewport();
    glClearColor(0.05f + heat * 0.10f, 0.06f, 0.10f + (od ? pulse * 0.08f : 0), 1.0f);
    glClear(GL_DEPTH_BUFFER_BIT);

    drawSky(clockT, heat);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    float top = 0.1f * std::tan((45.0f - punch * 2.5f) * 3.14159f / 360.0f);
    float right = top * WIN_W / WIN_H;
    glFrustum(-right, right, -top, top, 0.1, 100.0);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glEnable(GL_DEPTH_TEST);
    glDisable(GL_BLEND);
    float kick = std::min(shake, 0.6f) * 0.3f;
    glTranslatef(std::sin(clockT * 47) * kick, 0.9f + std::cos(clockT * 39) * kick, -25.5f);
    glRotatef(-25.0f, 1, 0, 0);
    glRotatef(std::sin(clockT * 31) * kick, 0, 0, 1);

    toonBox(0, 0, -0.75f, ARENA_W, ARENA_H, 0.5f, 0.16f + heat * 0.15f, 0.22f, 0.42f);
    float cr, cg, cb;
    hue(clockT * 1.5f, cr, cg, cb);
    for (int side = -1; side <= 1; side += 2)
        toonBox(0, side * (HALF_H - 0.2f), 0, ARENA_W, 0.4f, 1.0f,
            0.35f + std::max(railFlash, heat) * 0.65f, 0.42f + railFlash * 0.58f, 0.55f + railFlash * 0.45f);
    for (float y = -HALF_H + 1.2f; y <= HALF_H - 1.2f; y += 1.6f)
        drawBox(0, y, -0.45f, 0.25f, 0.8f, 0.15f, 0.28f, 0.34f, 0.46f);
    if (targetLive) {
        glPushMatrix();
        glTranslatef(targetX, targetY, 0);
        glRotatef(clockT * 160.0f, 0.3f, 0.5f, 1.0f);
        float s = 0.8f + pulse * 0.25f;
        toonBox(0, 0, 0, s, s, s, 1.0f, 0.82f, 0.1f);
        glPopMatrix();
    }
    for (int i = 0; i < 2; i++) {
        bool p = i == 0;
        float fl = p ? playerFlash : aiFlash;
        float h = paddleH(p);
        glPushMatrix();
        glTranslatef(p ? PLAYER_X - fl * 0.45f : AI_X + fl * 0.45f, p ? playerY : aiY, 0);
        glRotatef(p ? playerTilt : aiTilt, 0, 0, 1);
        float r = p ? (od ? 1.0f : 0.2f) : 0.95f;
        float g = p ? (od ? 0.5f + pulse * 0.4f : 0.92f) : 0.3f;
        float b = p ? (od ? 0.05f : 0.45f) : 0.35f;
        toonBox(0, 0, 0, PADDLE_W + fl * 0.25f, h - fl * 0.3f, 1.0f + fl * 0.3f,
            r + (1 - r) * fl, g + (1 - g) * fl, b + (1 - b) * fl);
        glPopMatrix();
    }
    drawBox(ballX, ballY, -0.48f, BALL * 1.1f, BALL * 1.1f, 0.04f, 0.04f, 0.05f, 0.08f);
    glPushMatrix();
    glTranslatef(ballX, ballY, 0);
    glRotatef(spin, 0.4f, 1.0f, 0.3f);
    toonBox(0, 0, 0, BALL * (1 - squash * 0.35f), BALL * (1 + squash * 0.35f), BALL * (1 + squash * 0.35f),
        1.0f, smashBall ? 0.35f : 0.85f, smashBall ? 0.05f : 0.2f + squash * 0.8f);
    glPopMatrix();

    // Additive glow: trail, sparks, shockwaves
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE);
    glDepthMask(GL_FALSE);
    for (size_t i = 1; i < trail.size(); i++) {
        float k = 1.0f - i / (float)trail.size();
        float s = BALL * k * (smashBall ? 1.3f : 0.6f + heat * 0.4f);
        drawBox(trail[i].first, trail[i].second, 0, s, s, s, (od ? cr : 1.0f) * k, (od ? cg : 0.65f) * k, (od ? cb : 0.1f) * k);
    }
    if (megaArmed) {                         // energy orbiting your paddle
        for (int i = 0; i < 12; i++) {
            float a = clockT * 6 + i * 0.5236f;
            drawBox(PLAYER_X + std::cos(a) * 1.3f, playerY + std::sin(a) * 2.3f, 0.3f,
                0.25f, 0.25f, 0.25f, 1.0f, 0.55f, 0.1f);
        }
        float glow = 0.25f + pulse * 0.25f;
        drawBox(PLAYER_X, playerY, 0, 1.3f, PADDLE_H + 0.7f, 1.4f, glow, glow * 0.45f, 0);
    }
    if (megaBall && trail.size() > 1) {      // crackling lightning behind the ball
        for (int bolt = 0; bolt < 3; bolt++) {
            glLineWidth(bolt == 0 ? 5.0f : 2.0f);
            glColor4f(1.0f, bolt == 0 ? 0.45f : 0.9f, bolt == 0 ? 0.05f : 0.5f, 0.9f);
            glBegin(GL_LINE_STRIP);
            glVertex3f(ballX, ballY, 0.2f);
            for (size_t i = 1; i < trail.size(); i++)
                glVertex3f(trail[i].first, trail[i].second + rnd(-0.6f, 0.6f), 0.2f);
            glEnd();
        }
        drawBox(ballX, ballY, 0, BALL * 2, BALL * 2, BALL * 2, 0.5f, 0.2f, 0.02f);
    }
    for (const auto& p : particles) {
        float k = p.life / p.maxLife, s = p.size * k;
        drawBox(p.x, p.y, p.z, s, s, s, p.r * k, p.g * k, p.b * k);
    }
    glLineWidth(3.0f);
    for (const auto& q : rings) {
        float base = (0.5f + q.age * 9.0f) * q.scale;
        glColor4f(q.r, q.g, q.b, 0.55f * std::max(0.0f, 1.0f - q.age / 0.4f));
        glBegin(GL_LINE_LOOP);
        for (int i = 0; i < 36; i++)
        {
            float radius = base * (i % 3 == 0 ? 1.45f : 1.0f);
            glVertex3f(q.x + std::cos(i * 0.1745f) * radius, q.y + std::sin(i * 0.1745f) * radius, 0.3f);
        }
        glEnd();
    }
    glDepthMask(GL_TRUE);

    // HUD in screen pixels
    glDisable(GL_DEPTH_TEST);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, WIN_W, 0, WIN_H, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    if (screenFlash > 0) quad(0, 0, WIN_W, WIN_H, flashR, flashG, flashB, screenFlash);

    for (int i = 0; i < 2; i++) {
        bool you = i == 0;
        float mid = you ? 110.0f : WIN_W - 110.0f;
        float r = you ? 0.3f : 1.0f, g = you ? 0.95f : 0.35f, b = you ? 0.55f : 0.45f;
        float hop = std::sin((you ? bounceYou : bounceAi) * 9.42f) * 10.0f;
        int sc = you ? playerScore : aiScore;
        text(you ? "YOU" : "CPU", mid, WIN_H - 36.0f, false, r, g, b);
        text(std::to_string(sc), mid, WIN_H - 90.0f + hop, true, 1, 1, 1);
        for (int k = 0; k < WIN_SCORE; k++)
            quad(mid - 46 + k * 20, WIN_H - 108.0f, 12, 8, k < sc ? r : 0.35f, k < sc ? g : 0.35f, k < sc ? b : 0.4f, 1);
    }
    text("SCORE " + std::to_string((long long)(shownPoints + 0.5f)), WIN_W * 0.5f, WIN_H - 34.0f, false, 1, 1, 1);
    text((newRecord ? "NEW BEST " : "BEST ") + std::to_string(bestPoints), WIN_W * 0.5f, WIN_H - 60.0f,
        false, 1.0f, newRecord ? 0.85f : 0.65f, 0.3f);
    if (rally > 1) text("RALLY " + std::to_string(rally), WIN_W * 0.5f, WIN_H - 86.0f, false, 1, 1 - heat * 0.6f, 1 - heat);

    // Crank meter: bare blocks, rattles hard at 11
    bool max = level() >= MAX_CRANK;
    float sx = max ? std::sin(clockT * 61) * 5.0f : 0, sy = max ? std::cos(clockT * 53) * 4.0f : 0;
    text(megaArmed ? "MEGA SMASH READY!" : max ? "PRESS SPACE!" :
        "CRANK " + std::to_string(level()) + (level() >= 8 ? "  CURVE SHOTS" : level() >= 4 ? "  POWER SHOTS" : "/11"), WIN_W * 0.5f + sx, 62 + sy, false,
        1.0f, max ? 0.3f : 0.9f, max ? 0.2f : 0.6f);
    for (int i = 0; i < MAX_CRANK; i++) {
        float x = 216.0f + i * 48.0f + sx, y = 26 + sy + (max ? std::sin(clockT * 40 + i * 1.7f) * 3.0f : 0);
        float part = std::clamp(shownCrank - i, 0.0f, 1.0f);
        quad(x, y, 42, 24, 0.22f, 0.22f, 0.28f, 1);
        quad(x, y, 42 * part, 24, 1.0f, 0.85f - i * 0.065f, 0.12f, 1);
    }

    for (const auto& u : popups) {
        bool word = u.s[0] != '+';
        float pop = u.age < 0.1f ? 2.4f - 14.0f * u.age : 1.0f;
        float shrink = std::min(1.0f, (0.8f - u.age) / 0.2f);
        float rise = 110.0f * (1.0f - std::exp(-u.age * 5.0f));              // shoots up, then hangs
        textPx(u.s, u.x, u.y + rise, (word ? 3.0f : 2.2f) * pop * shrink, 0,
            1.0f, word ? 0.55f : 0.95f, word ? 0.15f : 0.4f);
    }
    if (started && !paused && serveTimer > 0) {
        text(std::to_string((int)std::ceil(serveTimer / 0.4f)), WIN_W * 0.5f, WIN_H * 0.5f + 2, true, 1, 1, 1);
    }
    if (started) drawBanner();

    bool over = playerScore >= WIN_SCORE || aiScore >= WIN_SCORE;
    if (!started || paused || over) {
        quad(0, 0, WIN_W, WIN_H, 0, 0, 0.04f, 0.75f);
        const char* title = !started ? "CRANK PONG" : paused ? "PAUSED" : playerScore >= WIN_SCORE ? "VICTORY!" : "CPU WINS";
        text(title, WIN_W * 0.5f, 420, true, 1, 0.85f, 0.25f);
        if (over) {
            text("Score  " + std::to_string(points), WIN_W * 0.5f, 372, false, 1, 1, 1);
            text("Best rally  " + std::to_string(bestRally), WIN_W * 0.5f, 342, false, 1, 1, 1);
            text("Win streak  " + std::to_string(streak), WIN_W * 0.5f, 312, false, 1, 1, 1);
        }
        else {
            text("W / S  or  Up / Down to move", WIN_W * 0.5f, 372, false, 1, 1, 1);
            text("Hit the ball for bonus Crank", WIN_W * 0.5f, 342, false, 1, 1, 1);
            text("At Crank 11 press Space to Mega Smash", WIN_W * 0.5f, 312, false, 1, 1, 1);
        }
        if (std::fmod(clockT, 1.0f) < 0.65f)   // old-school blinking prompt
            text(!started ? "PRESS ENTER" : paused ? "P TO RESUME" : "R TO REMATCH", WIN_W * 0.5f, 244, false, 0.4f, 1.0f, 0.6f);
        text("F11 fullscreen    ESC to quit", WIN_W * 0.5f, 210, false, 0.6f, 0.65f, 0.8f);
    }
    SwapBuffers(hdc);
}

LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM w, LPARAM l) {
    if (msg == WM_CLOSE || msg == WM_DESTROY) { isRunning = false; return 0; }
    return DefWindowProcW(hwnd, msg, w, l);
}

int main() {
    srand((unsigned)time(0));
    timeBeginPeriod(1);
    AudioEngine audio;
    gAudio = &audio;
    HINSTANCE inst = GetModuleHandleW(NULL);
    WNDCLASSW wc = {};
    wc.lpfnWndProc = WindowProc;
    wc.hInstance = inst;
    wc.lpszClassName = L"JuicyPong";
    wc.hCursor = LoadCursorW(NULL, IDC_ARROW);
    RegisterClassW(&wc);
    DWORD style = WS_OVERLAPPEDWINDOW;
    RECT rect = { 0, 0, WIN_W, WIN_H };
    AdjustWindowRect(&rect, style, FALSE);
    HWND hwnd = CreateWindowW(L"JuicyPong", L"3D Pong [CRANK EDITION]", style | WS_VISIBLE,
        CW_USEDEFAULT, CW_USEDEFAULT, rect.right - rect.left, rect.bottom - rect.top, NULL, NULL, inst, NULL);
    hdc = GetDC(hwnd);
    PIXELFORMATDESCRIPTOR pfd = {};
    pfd.nSize = sizeof(pfd);
    pfd.nVersion = 1;
    pfd.dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER;
    pfd.iPixelType = PFD_TYPE_RGBA;
    pfd.cColorBits = 32;
    pfd.cDepthBits = 24;
    SetPixelFormat(hdc, ChoosePixelFormat(hdc, &pfd), &pfd);
    HGLRC glrc = wglCreateContext(hdc);
    wglMakeCurrent(hdc, glrc);
    std::ifstream("pong_best.txt") >> bestPoints;
    newMatch();

    auto prev = std::chrono::steady_clock::now();
    MSG msg = {};
    while (isRunning) {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        if (keyDown(VK_ESCAPE)) break;
        auto now = std::chrono::steady_clock::now();
        float dt = std::clamp(std::chrono::duration<float>(now - prev).count(), 0.001f, 0.05f);
        prev = now;
        static bool f11WasDown = false;
        bool f11Down = keyDown(VK_F11);
        if (f11Down && !f11WasDown && GetForegroundWindow() == hwnd) toggleFullscreen(hwnd);
        f11WasDown = f11Down;
        bool pDown = keyDown('P');
        if (pDown && !pWasDown) paused = !paused;
        pWasDown = pDown;
        if (paused) {
            render();
            Sleep(10);
            continue;
        }
        clockT += dt;
        shownCrank += (crank - shownCrank) * std::min(1.0f, dt * 10);
        shownPoints += (points - shownPoints) * std::min(1.0f, dt * 8);
        bounceYou = std::max(0.0f, bounceYou - dt * 2);
        bounceAi = std::max(0.0f, bounceAi - dt * 2);
        if (!started) {
            if (keyDown(VK_RETURN)) { started = true; newMatch(); }
            render();
            Sleep(10);
            continue;
        }

        auto fade = [dt](float& v, float rate) { v = std::max(0.0f, v - rate * dt); };
        fade(shake, 2.2f); fade(punch, 3.0f); fade(screenFlash, 2.0f); fade(squash, 5.0f);
        fade(playerFlash, 4.5f); fade(aiFlash, 4.5f); fade(railFlash, 4.5f);
        fade(slowMo, 1.0f);

        float gameDt = dt * (slowMo > 0 ? 0.35f : 1.0f);
        for (size_t i = 0; i < particles.size();) {
            Particle& p = particles[i];
            p.x += p.vx * gameDt; p.y += p.vy * gameDt; p.z += p.vz * gameDt;
            p.vz -= 18.0f * gameDt;
            p.life -= gameDt;
            if (p.life <= 0 || particles.size() > 2000) { p = particles.back(); particles.pop_back(); }
            else i++;
        }
        float msgDt = hitStop > 0 ? dt * 0.15f : gameDt;   //crawl during hit-stop
        bannerAge += msgDt;
        bannerTime = std::max(0.0f, bannerTime - msgDt);
        if (!bannerLanded && bannerAge >= 0.12f && bannerTime > 0) {
            bannerLanded = true;
            shake = std::max(shake, 0.3f); //the word hits the screen ofc my bro
            playSound(140, 45);
        }
        for (auto& u : popups) u.age += msgDt;
        popups.erase(std::remove_if(popups.begin(), popups.end(), [](const Popup& u) { return u.age > 0.8f; }), popups.end());
        for (auto& q : rings) q.age += gameDt;
        rings.erase(std::remove_if(rings.begin(), rings.end(), [](const Ring& q) { return q.age > 0.4f; }), rings.end());

        if (hitStop > 0) hitStop -= dt;
        else update(gameDt);
        float ease = 1.0f - std::exp(-10.0f * gameDt);   // same feel at any frame rate
        playerTilt += (std::clamp(-playerVel * 0.65f, -11.0f, 11.0f) - playerTilt) * ease;
        aiTilt += (std::clamp(aiVel * 0.65f, -11.0f, 11.0f) - aiTilt) * ease;
        render();
        Sleep(1);
    }
    isRunning = false;
    saveBest();
    gAudio = nullptr;
    wglMakeCurrent(NULL, NULL);
    wglDeleteContext(glrc);
    ReleaseDC(hwnd, hdc);
    DestroyWindow(hwnd);
    timeEndPeriod(1);
    return 0;
}