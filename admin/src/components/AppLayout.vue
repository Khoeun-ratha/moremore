<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import {
  ArrowDown,
  ChatDotRound,
  Collection,
  DataLine,
  Document,
  Expand,
  Fold,
  Lock,
  Medal,
  SwitchButton,
  Trophy,
  User as UserIcon,
} from '@element-plus/icons-vue'
import { useAuthStore } from '../stores/auth'

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()

const navGroups = [
  {
    label: null,
    items: [{ path: '/', label: 'Dashboard', icon: DataLine }],
  },
  {
    label: 'Content',
    items: [{ path: '/courses', label: 'Courses', icon: Collection }],
  },
  {
    label: 'People',
    items: [
      { path: '/users', label: 'Users', icon: UserIcon },
      { path: '/certificates', label: 'Certificates', icon: Medal },
    ],
  },
  {
    label: 'Engagement',
    items: [
      { path: '/feedback', label: 'Feedback', icon: ChatDotRound },
      { path: '/game-attempts', label: 'Game Attempts', icon: Trophy },
    ],
  },
  {
    label: 'Legal',
    items: [
      { path: '/terms-of-service', label: 'Terms & Conditions', icon: Document },
      { path: '/privacy-policy', label: 'Privacy Policy', icon: Lock },
    ],
  },
]
const navItems = navGroups.flatMap((g) => g.items)

const activeMenuPath = computed(() => {
  const match = navItems
    .filter((item) => (item.path === '/' ? route.path === '/' : route.path.startsWith(item.path)))
    .sort((a, b) => b.path.length - a.path.length)[0]
  return match?.path ?? '/'
})

const pageTitle = computed(() => (route.meta.title as string) ?? 'Learning Platform Admin')

const userLabel = computed(() => auth.user?.full_name ?? auth.user?.email ?? '')
const userInitial = computed(() => userLabel.value.charAt(0).toUpperCase() || '?')
const roleLabel = computed(() => (auth.isSuperAdmin ? 'Super admin' : 'Admin'))

// Desktop: the sidebar can collapse to icons (remembered per browser).
// Below 900px it becomes an off-canvas drawer opened from the header.
const COLLAPSE_KEY = 'admin.sidebarCollapsed'
const collapsed = ref(readCollapsed())
const isNarrow = ref(false)
const drawerOpen = ref(false)

function readCollapsed() {
  try {
    return localStorage.getItem(COLLAPSE_KEY) === '1'
  } catch {
    return false
  }
}

watch(collapsed, (v) => {
  try {
    localStorage.setItem(COLLAPSE_KEY, v ? '1' : '0')
  } catch {
    /* storage unavailable (private mode) — just don't persist */
  }
})

const media = window.matchMedia('(max-width: 900px)')
function syncNarrow() {
  isNarrow.value = media.matches
  if (!media.matches) drawerOpen.value = false
}
onMounted(() => {
  syncNarrow()
  media.addEventListener('change', syncNarrow)
})
onBeforeUnmount(() => media.removeEventListener('change', syncNarrow))

watch(() => route.fullPath, () => {
  drawerOpen.value = false
})

function toggleNav() {
  if (isNarrow.value) drawerOpen.value = !drawerOpen.value
  else collapsed.value = !collapsed.value
}

const sidebarCollapsed = computed(() => collapsed.value && !isNarrow.value)

async function handleLogout() {
  await auth.logout()
  router.push({ name: 'login' })
}
</script>

<template>
  <div class="shell" :class="{ 'shell--collapsed': sidebarCollapsed, 'shell--narrow': isNarrow }">
    <div v-if="isNarrow && drawerOpen" class="shell__scrim" @click="drawerOpen = false" />

    <aside class="app-sidebar" :class="{ 'is-open': drawerOpen }" aria-label="Main navigation">
      <div class="app-sidebar__brand">
        <div class="app-sidebar__logo">M</div>
        <div v-if="!sidebarCollapsed" class="app-sidebar__brand-text">
          <strong>MoreMore</strong>
          <span>Admin console</span>
        </div>
      </div>

      <nav class="app-sidebar__nav">
        <template v-for="group in navGroups" :key="group.label ?? 'root'">
          <div v-if="group.label && !sidebarCollapsed" class="app-sidebar__group">{{ group.label }}</div>
          <div v-else-if="group.label" class="app-sidebar__divider" />
          <el-tooltip
            v-for="item in group.items"
            :key="item.path"
            :content="item.label"
            placement="right"
            :disabled="!sidebarCollapsed"
          >
            <router-link
              :to="item.path"
              class="nav-item"
              :class="{ 'is-active': activeMenuPath === item.path }"
              :aria-current="activeMenuPath === item.path ? 'page' : undefined"
            >
              <el-icon class="nav-item__icon"><component :is="item.icon" /></el-icon>
              <span v-if="!sidebarCollapsed" class="nav-item__label">{{ item.label }}</span>
            </router-link>
          </el-tooltip>
        </template>
      </nav>
    </aside>

    <div class="shell__main">
      <header class="app-header">
        <div class="app-header__left">
          <el-button
            text
            circle
            class="app-header__toggle"
            :aria-label="isNarrow ? 'Open navigation' : sidebarCollapsed ? 'Expand sidebar' : 'Collapse sidebar'"
            @click="toggleNav"
          >
            <el-icon :size="18"><Expand v-if="sidebarCollapsed || isNarrow" /><Fold v-else /></el-icon>
          </el-button>
          <h1 class="app-header__title">{{ pageTitle }}</h1>
        </div>
        <el-dropdown trigger="click">
          <button type="button" class="app-header__user" aria-label="Account menu">
            <div class="app-header__avatar">{{ userInitial }}</div>
            <div class="app-header__who">
              <span class="app-header__name">{{ userLabel }}</span>
              <span class="app-header__role">{{ roleLabel }}</span>
            </div>
            <el-icon class="app-header__caret"><ArrowDown /></el-icon>
          </button>
          <template #dropdown>
            <el-dropdown-menu>
              <el-dropdown-item disabled>{{ auth.user?.email }}</el-dropdown-item>
              <el-dropdown-item divided :icon="SwitchButton" @click="handleLogout">Log out</el-dropdown-item>
            </el-dropdown-menu>
          </template>
        </el-dropdown>
      </header>
      <main class="app-main">
        <slot />
      </main>
    </div>
  </div>
</template>

<style scoped>
.shell {
  --sidebar-w: 240px;
  display: flex;
  min-height: 100vh;
}

.shell--collapsed {
  --sidebar-w: 72px;
}

.shell__main {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
}

.shell__scrim {
  position: fixed;
  inset: 0;
  background: rgba(0, 0, 0, 0.55);
  backdrop-filter: blur(2px);
  z-index: 40;
  animation: fade-in 0.2s ease;
}

@keyframes fade-in {
  from {
    opacity: 0;
  }
}

.app-sidebar {
  width: var(--sidebar-w);
  flex-shrink: 0;
  background: var(--surface-card);
  border-right: 1px solid var(--surface-border);
  display: flex;
  flex-direction: column;
  position: sticky;
  top: 0;
  height: 100vh;
  overflow-y: auto;
  transition: width 0.25s var(--ease-out);
}

.shell--narrow .app-sidebar {
  position: fixed;
  left: 0;
  top: 0;
  z-index: 50;
  width: 260px;
  background: var(--surface-card);
  border-right: 1px solid var(--surface-border);
  transform: translateX(-100%);
  transition: transform 0.28s var(--ease-out);
}

.shell--narrow .app-sidebar.is-open {
  transform: none;
}

.app-sidebar__brand {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 18px 18px 14px;
  min-height: 68px;
}

.app-sidebar__logo {
  width: 36px;
  height: 36px;
  border-radius: 11px;
  background: var(--brand-500);
  transition: transform 0.4s var(--ease-out);
  color: #fff;
  font-weight: 800;
  font-size: 16px;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.app-sidebar__brand:hover .app-sidebar__logo {
  transform: rotate(-8deg) scale(1.06);
}

.app-sidebar__brand-text {
  display: flex;
  flex-direction: column;
  line-height: 1.2;
  white-space: nowrap;
}

.app-sidebar__brand-text strong {
  font-size: 15px;
  letter-spacing: -0.01em;
}

.app-sidebar__brand-text span {
  font-size: 12px;
  color: var(--text-secondary);
}

.app-sidebar__nav {
  padding: 4px 12px 20px;
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.app-sidebar__group {
  margin: 14px 10px 6px;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--text-secondary);
  opacity: 0.8;
}

.app-sidebar__divider {
  height: 1px;
  margin: 10px 8px;
  background: var(--surface-border);
}

.nav-item {
  position: relative;
  display: flex;
  align-items: center;
  gap: 12px;
  height: 42px;
  padding: 0 12px;
  border-radius: 11px;
  color: var(--text-primary);
  text-decoration: none;
  font-size: 14px;
  white-space: nowrap;
  transition: background-color 0.18s ease, color 0.18s ease, transform 0.18s var(--ease-out);
}

.shell--collapsed .nav-item {
  justify-content: center;
  padding: 0;
}

.nav-item:hover {
  background: rgba(var(--brand-rgb), 0.07);
}

.shell:not(.shell--collapsed) .nav-item:hover {
  transform: translateX(2px);
}

.nav-item:focus-visible {
  outline: 2px solid var(--brand-400);
  outline-offset: 1px;
}

.nav-item__icon {
  font-size: 18px;
  color: var(--text-secondary);
  transition: color 0.18s ease;
}

.nav-item.is-active {
  background: rgba(var(--brand-rgb), 0.12);
  color: var(--brand-600);
  font-weight: 600;
}

.nav-item.is-active .nav-item__icon {
  color: var(--brand-600);
}

.nav-item.is-active::before {
  content: '';
  position: absolute;
  left: -12px;
  top: 10px;
  bottom: 10px;
  width: 4px;
  border-radius: 0 4px 4px 0;
  background: var(--brand-500);
  animation: indicator-in 0.3s var(--ease-out);
}

@keyframes indicator-in {
  from {
    transform: scaleY(0);
  }
}

.app-header {
  height: 64px;
  background: var(--surface-card);
  border-bottom: 1px solid var(--surface-border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 0 20px 0 12px;
  position: sticky;
  top: 0;
  z-index: 10;
}

.app-header__left {
  display: flex;
  align-items: center;
  gap: 6px;
  min-width: 0;
}

.app-header__toggle {
  color: var(--text-secondary);
}

.app-header__title {
  margin: 0;
  font-size: 17px;
  font-weight: 700;
  letter-spacing: -0.01em;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.app-header__user {
  all: unset;
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 5px 10px 5px 5px;
  border-radius: 999px;
  cursor: pointer;
  transition: background-color 0.15s ease;
}

.app-header__user:hover,
.app-header__user:focus-visible {
  background: rgba(var(--brand-rgb), 0.08);
}

.app-header__avatar {
  width: 32px;
  height: 32px;
  border-radius: 50%;
  background: var(--brand-500);
  color: #fff;
  font-size: 13px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.app-header__who {
  display: flex;
  flex-direction: column;
  line-height: 1.2;
}

.app-header__name {
  font-size: 13.5px;
  font-weight: 600;
  color: var(--text-primary);
  max-width: 180px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.app-header__role {
  font-size: 11.5px;
  color: var(--text-secondary);
}

.app-header__caret {
  color: var(--text-secondary);
  font-size: 12px;
}

.app-main {
  padding: 24px 28px 48px;
  width: 100%;
  max-width: 1440px;
  margin: 0 auto;
}

@media (max-width: 640px) {
  .app-header__who {
    display: none;
  }

  .app-main {
    padding: 16px 16px 40px;
  }
}
</style>
