<script setup lang="ts">
// Fixed, decorative "aurora" backdrop shared by every page (mounted once in
// App.vue): three blurred orbs in brand blue, gold and indigo, colored by the
// --orb-* tokens in style.css. Animates transform only, so it stays on the
// GPU and never triggers layout. Freezes under prefers-reduced-motion.
</script>

<template>
  <div class="bg" aria-hidden="true">
    <div class="bg__orb bg__orb--1" />
    <div class="bg__orb bg__orb--2" />
    <div class="bg__orb bg__orb--3" />
  </div>
</template>

<style scoped>
.bg {
  position: fixed;
  inset: 0;
  z-index: -1;
  overflow: hidden;
  pointer-events: none;
  background: var(--surface-bg);
}

.bg__orb {
  position: absolute;
  border-radius: 9999px;
  filter: blur(90px);
  will-change: transform;
}

.bg__orb--1 {
  width: 46vw;
  height: 46vw;
  left: -12vw;
  top: -14vw;
  background: var(--orb-1);
  animation: float-a 22s ease-in-out infinite;
}

.bg__orb--2 {
  width: 52vw;
  height: 52vw;
  left: 26vw;
  bottom: -30vw;
  background: var(--orb-2);
  animation: float-c 26s ease-in-out infinite;
}

.bg__orb--3 {
  width: 40vw;
  height: 40vw;
  right: -14vw;
  top: 22vh;
  background: var(--orb-3);
  animation: float-b 24s ease-in-out infinite;
}

@keyframes float-a {
  0%, 100% { transform: translate(0, 0) scale(1); }
  50% { transform: translate(6vw, 5vh) scale(1.08); }
}

@keyframes float-b {
  0%, 100% { transform: translate(0, 0) scale(1); }
  50% { transform: translate(-7vw, 6vh) scale(1.06); }
}

@keyframes float-c {
  0%, 100% { transform: translate(0, 0) scale(1); }
  50% { transform: translate(5vw, -6vh) scale(1.05); }
}

/* Phones: bigger, static orbs so the glow still covers a narrow screen. */
@media (max-width: 640px) {
  .bg__orb--1 { width: 90vw; height: 90vw; }
  .bg__orb--2 { width: 100vw; height: 100vw; left: 0; }
  .bg__orb--3 { width: 80vw; height: 80vw; }
  .bg__orb { animation: none; }
}

@media (prefers-reduced-motion: reduce) {
  .bg__orb {
    animation: none;
  }
}
</style>
