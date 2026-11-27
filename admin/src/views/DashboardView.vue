<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { ChatDotRound, Collection, Medal, Plus, Right, Trophy, User } from '@element-plus/icons-vue'
import { listCourses } from '../api/courses'
import { listUsers } from '../api/users'
import { listCertificates } from '../api/certificates'
import { listFeedback } from '../api/feedback'
import { getLeaderboard } from '../api/games'
import { useAuthStore } from '../stores/auth'
import type { Certificate, Feedback, LeaderboardEntry } from '../types/api'

const router = useRouter()
const auth = useAuthStore()

const loading = ref(true)
const failed = ref(false)
const courseCount = ref(0)
const learnerCount = ref(0)
const adminCount = ref(0)
const certificateCount = ref(0)
const newFeedbackCount = ref(0)
const recentFeedback = ref<Feedback[]>([])
const recentCertificates = ref<Certificate[]>([])
const leaders = ref<LeaderboardEntry[]>([])

const greeting = computed(() => {
  const hour = new Date().getHours()
  const part = hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening'
  const first = auth.user?.full_name?.split(' ')[0]
  return first ? `${part}, ${first}` : part
})

const stats = computed(() => [
  { label: 'Courses', value: courseCount.value, icon: Collection, tone: 'indigo', to: '/courses' },
  {
    label: 'Learners',
    value: learnerCount.value,
    hint: adminCount.value ? `+ ${adminCount.value} admin${adminCount.value === 1 ? '' : 's'}` : undefined,
    icon: User,
    tone: 'teal',
    to: '/users',
  },
  { label: 'Certificates issued', value: certificateCount.value, icon: Medal, tone: 'amber', to: '/certificates' },
  {
    label: 'New feedback',
    value: newFeedbackCount.value,
    hint: newFeedbackCount.value ? 'Waiting for review' : 'All caught up',
    icon: ChatDotRound,
    tone: 'rose',
    to: '/feedback',
  },
])

function relativeTime(iso: string) {
  const diff = Date.now() - new Date(iso).getTime()
  const minutes = Math.round(diff / 60000)
  if (minutes < 1) return 'just now'
  if (minutes < 60) return `${minutes}m ago`
  const hours = Math.round(minutes / 60)
  if (hours < 24) return `${hours}h ago`
  const days = Math.round(hours / 24)
  if (days < 30) return `${days}d ago`
  return new Date(iso).toLocaleDateString()
}

function initials(name: string) {
  return name
    .split(' ')
    .filter(Boolean)
    .slice(0, 2)
    .map((p) => p[0]!.toUpperCase())
    .join('')
}

async function load() {
  loading.value = true
  failed.value = false
  try {
    const [courses, users, certs, feedback, board] = await Promise.all([
      listCourses({ page: 1, page_size: 1 }),
      listUsers(),
      listCertificates({ page: 1, page_size: 5 }),
      listFeedback({ page: 1, page_size: 5, status: 'new' }),
      getLeaderboard(5),
    ])
    courseCount.value = courses.total
    learnerCount.value = users.filter((u) => u.role === 'user').length
    adminCount.value = users.length - learnerCount.value
    certificateCount.value = certs.total
    recentCertificates.value = certs.items
    newFeedbackCount.value = feedback.total
    recentFeedback.value = feedback.items
    leaders.value = board
  } catch {
    failed.value = true
  } finally {
    loading.value = false
  }
}

onMounted(load)
</script>

<template>
  <div class="page-header">
    <div>
      <h2>{{ greeting }}</h2>
      <p>Here's what's happening across your platform today.</p>
    </div>
    <div class="page-header__actions">
      <el-button :icon="Plus" type="primary" @click="router.push({ name: 'courses', query: { create: '1' } })">
        New course
      </el-button>
    </div>
  </div>

  <el-alert
    v-if="failed"
    type="error"
    show-icon
    :closable="false"
    title="Couldn't load the dashboard"
    description="Check that the backend is running, then try again."
    class="dash-alert"
  >
    <el-button size="small" @click="load">Retry</el-button>
  </el-alert>

  <div class="stat-grid">
    <button
      v-for="s in stats"
      :key="s.label"
      type="button"
      class="stat-card"
      :aria-label="`${s.label}: ${s.value}. Open ${s.label}`"
      @click="router.push(s.to)"
    >
      <div class="stat-card__top">
        <div class="stat-card__icon" :class="`stat-card__icon--${s.tone}`">
          <el-icon><component :is="s.icon" /></el-icon>
        </div>
        <el-icon class="stat-card__go"><Right /></el-icon>
      </div>
      <el-skeleton v-if="loading" animated :rows="0" class="stat-card__skeleton">
        <template #template><el-skeleton-item variant="h1" style="width: 56px; height: 30px" /></template>
      </el-skeleton>
      <div v-else class="stat-card__value">{{ s.value.toLocaleString() }}</div>
      <div class="stat-card__label">{{ s.label }}</div>
      <div v-if="s.hint && !loading" class="stat-card__hint">{{ s.hint }}</div>
    </button>
  </div>

  <div class="panel-grid">
    <section class="surface-card panel">
      <header class="panel__head">
        <h3>Feedback to review</h3>
        <el-button link type="primary" @click="router.push('/feedback')">View all</el-button>
      </header>
      <el-skeleton v-if="loading" animated :rows="4" />
      <el-empty v-else-if="!recentFeedback.length" :image-size="72" description="No new feedback — you're all caught up." />
      <ul v-else class="list">
        <li v-for="f in recentFeedback" :key="f.id">
          <router-link :to="`/feedback/${f.id}`" class="list__row">
            <div class="avatar avatar--rose">{{ initials(f.user_full_name) }}</div>
            <div class="list__main">
              <div class="list__title">{{ f.subject }}</div>
              <div class="list__sub">
                {{ f.user_full_name }} ·
                {{ f.type === 'lesson_suggestion' ? 'Lesson suggestion' : 'Feedback' }}
              </div>
            </div>
            <span class="list__meta">{{ relativeTime(f.created_at) }}</span>
          </router-link>
        </li>
      </ul>
    </section>

    <section class="surface-card panel">
      <header class="panel__head">
        <h3><el-icon class="panel__icon"><Trophy /></el-icon> Quick Challenge leaders</h3>
        <el-button link type="primary" @click="router.push('/game-attempts')">All attempts</el-button>
      </header>
      <el-skeleton v-if="loading" animated :rows="4" />
      <el-empty v-else-if="!leaders.length" :image-size="72" description="No one has played yet." />
      <ol v-else class="list">
        <li v-for="l in leaders" :key="l.user_id" class="list__row">
          <div class="rank" :class="`rank--${l.rank}`">{{ l.rank }}</div>
          <div class="list__main">
            <div class="list__title">{{ l.full_name }}</div>
            <el-progress :percentage="l.percentage" :show-text="false" :stroke-width="6" />
          </div>
          <span class="list__score">{{ l.score }}/{{ l.total }}</span>
        </li>
      </ol>
    </section>

    <section class="surface-card panel panel--wide">
      <header class="panel__head">
        <h3>Latest certificates</h3>
        <el-button link type="primary" @click="router.push('/certificates')">View all</el-button>
      </header>
      <el-skeleton v-if="loading" animated :rows="3" />
      <el-empty v-else-if="!recentCertificates.length" :image-size="72" description="No certificates issued yet." />
      <ul v-else class="list">
        <li v-for="c in recentCertificates" :key="c.id">
          <router-link :to="`/certificates/${c.id}`" class="list__row">
            <div class="avatar avatar--amber"><el-icon><Medal /></el-icon></div>
            <div class="list__main">
              <div class="list__title">{{ c.user_full_name }}</div>
              <div class="list__sub">{{ c.course_title }}</div>
            </div>
            <span class="list__meta">{{ relativeTime(c.issued_at) }}</span>
          </router-link>
        </li>
      </ul>
    </section>
  </div>
</template>

<style scoped>
.dash-alert {
  margin-bottom: 16px;
}

.stat-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(210px, 1fr));
  gap: 16px;
  margin-bottom: 20px;
}

@media (max-width: 640px) {
  .stat-grid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 12px;
  }

  .stat-card {
    padding: 14px;
  }

  .stat-card__value {
    font-size: 24px;
  }
}

.stat-card {
  all: unset;
  box-sizing: border-box;
  display: flex;
  flex-direction: column;
  justify-content: flex-start;
  text-align: left;
  cursor: pointer;
  background: var(--grad-card);
  border: 1px solid var(--surface-border);
  border-radius: var(--radius-lg);
  box-shadow: var(--shadow-sm);
  padding: 18px 20px;
  transition: box-shadow 0.2s var(--ease-out), transform 0.2s var(--ease-out), border-color 0.2s ease;
}

.stat-card:hover {
  box-shadow: var(--shadow-md);
  transform: translateY(-2px);
  border-color: rgba(var(--brand-rgb), 0.55);
}

.stat-card:focus-visible {
  outline: 3px solid rgba(var(--brand-rgb), 0.35);
  outline-offset: 2px;
}

.stat-card__top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 14px;
}

.stat-card__go {
  color: var(--text-secondary);
  opacity: 0;
  transform: translateX(-4px);
  transition: opacity 0.2s ease, transform 0.2s var(--ease-out);
}

.stat-card:hover .stat-card__go,
.stat-card:focus-visible .stat-card__go {
  opacity: 1;
  transform: none;
}

.stat-card__icon {
  width: 40px;
  height: 40px;
  border-radius: 12px;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 20px;
  color: #fff;
}

.stat-card__icon--indigo { background: rgba(15, 98, 254, 0.14); color: #4589ff; border: 1px solid #2a3658; }
.stat-card__icon--teal { background: rgba(14, 165, 233, 0.14); color: #38bdf8; border: 1px solid #1f3b4d; }
.stat-card__icon--amber { background: rgba(245, 158, 11, 0.12); color: #fbbf24; border: 1px solid #4a3b1a; }
.stat-card__icon--rose { background: rgba(217, 45, 32, 0.12); color: #f97066; border: 1px solid #4d2422; }

.stat-card__value {
  font-size: 30px;
  font-weight: 700;
  letter-spacing: -0.02em;
  line-height: 1.2;
  font-variant-numeric: tabular-nums;
}

.stat-card__skeleton {
  height: 36px;
}

.stat-card__label {
  color: var(--text-secondary);
  font-size: 13.5px;
  margin-top: 2px;
}

.stat-card__hint {
  margin-top: 8px;
  font-size: 12px;
  color: var(--brand-600);
  font-weight: 500;
}

.panel-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 16px;
}

.panel--wide {
  grid-column: 1 / -1;
}

@media (max-width: 1000px) {
  .panel-grid {
    grid-template-columns: 1fr;
  }
}

.panel__head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 8px;
}

.panel__head h3 {
  margin: 0;
  font-size: 15px;
  font-weight: 650;
  display: flex;
  align-items: center;
  gap: 6px;
}

.panel__icon {
  color: #fbbf24;
}

.list {
  list-style: none;
  margin: 0;
  padding: 0;
}

.list__row {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 10px 8px;
  margin: 0 -8px;
  border-radius: 12px;
  color: inherit;
  text-decoration: none;
  transition: background-color 0.15s ease;
}

a.list__row:hover {
  background: var(--brand-50);
}

.list__main {
  flex: 1;
  min-width: 0;
}

.list__title {
  font-weight: 600;
  font-size: 14px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  margin-bottom: 2px;
}

.list__sub {
  color: var(--text-secondary);
  font-size: 12.5px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.list__meta {
  color: var(--text-secondary);
  font-size: 12px;
  flex-shrink: 0;
}

.list__score {
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  flex-shrink: 0;
}

.avatar,
.rank {
  width: 36px;
  height: 36px;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 13px;
  font-weight: 700;
  flex-shrink: 0;
}

.avatar--rose { background: rgba(217, 45, 32, 0.16); color: #f97066; }
.avatar--amber { background: rgba(245, 158, 11, 0.16); color: #fbbf24; font-size: 16px; }

.rank { background: var(--brand-50); color: var(--brand-700); }
.rank--1 { background: #f59e0b; color: #1f1300; }
.rank--2 { background: #9ca3af; color: #111827; }
.rank--3 { background: #ea580c; color: #fff; }
</style>
