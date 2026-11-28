<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import { ElMessage, ElMessageBox } from 'element-plus'
import { ArrowDown, Edit, Search, TrendCharts } from '@element-plus/icons-vue'
import { listUsers, resetUserPassword, updateUser } from '../../api/users'
import type { User, UserRole } from '../../types/api'
import { useAuthStore } from '../../stores/auth'
import { mediaUrl } from '../../utils/media'
import { extractErrorMessage } from '../../utils/errorMessage'

const errorMessage = extractErrorMessage

const auth = useAuthStore()
const router = useRouter()
const users = ref<User[]>([])
const loading = ref(false)

const roleTagType: Record<UserRole, 'info' | 'success' | 'danger'> = {
  user: 'info',
  admin: 'success',
  super_admin: 'danger',
}

const roleLabel: Record<UserRole, string> = {
  user: 'user',
  admin: 'admin',
  super_admin: 'super admin',
}

/** Only a super admin may manage another admin/super-admin account; anyone
 * with admin access can still manage a plain user. Mirrors the backend's
 * `_require_super_admin_for_admin_target` check. */
function canManage(user: User): boolean {
  return auth.isSuperAdmin || user.role === 'user'
}

async function load() {
  loading.value = true
  try {
    users.value = await listUsers()
  } finally {
    loading.value = false
  }
}

onMounted(load)

// Client-side filtering: the users endpoint returns everyone in one call.
type Segment = 'all' | 'learners' | 'admins' | 'inactive'
const segment = ref<Segment>('all')
const query = ref('')
const page = ref(1)
const pageSize = 15

const segmentCounts = computed(() => ({
  all: users.value.length,
  learners: users.value.filter((u) => u.role === 'user').length,
  admins: users.value.filter((u) => u.role !== 'user').length,
  inactive: users.value.filter((u) => !u.is_active).length,
}))

const filteredUsers = computed(() => {
  const q = query.value.trim().toLowerCase()
  return users.value.filter((u) => {
    if (segment.value === 'learners' && u.role !== 'user') return false
    if (segment.value === 'admins' && u.role === 'user') return false
    if (segment.value === 'inactive' && u.is_active) return false
    if (!q) return true
    return [u.full_name, u.email, u.phone ?? ''].some((v) => v.toLowerCase().includes(q))
  })
})

const pagedUsers = computed(() => filteredUsers.value.slice((page.value - 1) * pageSize, page.value * pageSize))

watch([segment, query], () => {
  page.value = 1
})

function rowClass({ row }: { row: User }) {
  return row.is_active ? '' : 'is-inactive'
}

function initials(name: string) {
  return (
    name
      .split(' ')
      .filter(Boolean)
      .slice(0, 2)
      .map((p) => p[0]!.toUpperCase())
      .join('') || '?'
  )
}

function joined(iso: string) {
  return new Date(iso).toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' })
}

async function setRole(user: User, role: UserRole) {
  if (role === user.role) return
  try {
    await updateUser(user.id, { role })
    ElMessage.success(`${user.email} is now ${roleLabel[role]}`)
    await load()
  } catch (err) {
    ElMessage.error(errorMessage(err, 'Could not update role.'))
  }
}

async function toggleActive(user: User) {
  if (user.is_active) {
    try {
      await ElMessageBox.confirm(
        `${user.full_name} won't be able to sign in until you reactivate the account.`,
        'Deactivate account?',
        { type: 'warning', confirmButtonText: 'Deactivate' },
      )
    } catch {
      return
    }
  }
  try {
    await updateUser(user.id, { is_active: !user.is_active })
    ElMessage.success(user.is_active ? 'Account deactivated' : 'Account reactivated')
    await load()
  } catch (err) {
    ElMessage.error(errorMessage(err, 'Could not update status.'))
  }
}

function viewProgress(user: User) {
  router.push({ name: 'user-progress', params: { id: user.id } })
}

const dialogVisible = ref(false)
const editingUser = ref<User | null>(null)
const form = reactive({ full_name: '', send_reset: false })
const saving = ref(false)

function openEditDialog(user: User) {
  editingUser.value = user
  Object.assign(form, { full_name: user.full_name, send_reset: false })
  dialogVisible.value = true
}

async function handleSave() {
  const user = editingUser.value
  if (!user) return

  if (form.send_reset) {
    try {
      await ElMessageBox.confirm(
        `Send a password-reset link to ${user.email}? They choose the new password themselves.`,
        'Reset password',
        { type: 'warning' },
      )
    } catch {
      return
    }
  }

  saving.value = true
  try {
    const profileChanges: Partial<Pick<User, 'full_name'>> = {}
    if (form.full_name !== user.full_name) profileChanges.full_name = form.full_name
    if (Object.keys(profileChanges).length > 0) {
      await updateUser(user.id, profileChanges)
    }
    if (form.send_reset) {
      await resetUserPassword(user.id)
    }
    ElMessage.success(form.send_reset ? `User updated — reset link sent to ${user.email}` : 'User updated')
    dialogVisible.value = false
    await load()
  } catch (err) {
    ElMessage.error(errorMessage(err, 'Could not save changes.'))
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <div class="page-header">
    <div>
      <h2>Users</h2>
      <p>Manage member access, roles, and account status.</p>
    </div>
  </div>

  <div class="surface-card">
    <div class="toolbar-row users-toolbar">
      <el-radio-group v-model="segment" size="default">
        <el-radio-button value="all">All <span class="count">{{ segmentCounts.all }}</span></el-radio-button>
        <el-radio-button value="learners">Learners <span class="count">{{ segmentCounts.learners }}</span></el-radio-button>
        <el-radio-button value="admins">Admins <span class="count">{{ segmentCounts.admins }}</span></el-radio-button>
        <el-radio-button value="inactive">Inactive <span class="count">{{ segmentCounts.inactive }}</span></el-radio-button>
      </el-radio-group>
      <el-input
        v-model="query"
        :prefix-icon="Search"
        placeholder="Search name, email or phone"
        clearable
        class="users-search"
      />
    </div>

    <el-table :data="pagedUsers" v-loading="loading" :row-class-name="rowClass">
      <template #empty>
        <el-empty :image-size="80" :description="query ? `No users match “${query}”` : 'No users in this group yet'" />
      </template>
      <el-table-column label="Member" min-width="260">
        <template #default="{ row }">
          <div class="member">
            <el-avatar :size="36" :src="row.avatar_url ? mediaUrl(row.avatar_url) : undefined" class="member__avatar">
              {{ initials(row.full_name) }}
            </el-avatar>
            <div class="member__text">
              <div class="member__name">
                {{ row.full_name }}
                <span v-if="row.id === auth.user?.id" class="member__you">you</span>
              </div>
              <div class="member__email">{{ row.email }}</div>
            </div>
          </div>
        </template>
      </el-table-column>
      <el-table-column label="Phone" min-width="140">
        <template #default="{ row }">
          <span class="muted">{{ row.phone || '—' }}</span>
        </template>
      </el-table-column>
      <el-table-column label="Joined" min-width="120">
        <template #default="{ row }">
          <span class="muted">{{ joined(row.created_at) }}</span>
        </template>
      </el-table-column>
      <el-table-column label="Role" width="160">
        <template #default="{ row }">
          <el-dropdown v-if="auth.isSuperAdmin" trigger="click" @command="(role: UserRole) => setRole(row, role)">
            <el-tag :type="roleTagType[row.role as UserRole]" round style="cursor: pointer">
              {{ roleLabel[row.role as UserRole] }}
              <el-icon style="vertical-align: -2px"><ArrowDown /></el-icon>
            </el-tag>
            <template #dropdown>
              <el-dropdown-menu>
                <el-dropdown-item command="user" :disabled="row.role === 'user'">User</el-dropdown-item>
                <el-dropdown-item command="admin" :disabled="row.role === 'admin'">Admin</el-dropdown-item>
                <el-dropdown-item command="super_admin" :disabled="row.role === 'super_admin'">
                  Super admin
                </el-dropdown-item>
              </el-dropdown-menu>
            </template>
          </el-dropdown>
          <el-tag v-else :type="roleTagType[row.role as UserRole]" round>{{ roleLabel[row.role as UserRole] }}</el-tag>
        </template>
      </el-table-column>
      <el-table-column label="Active" width="100">
        <template #default="{ row }">
          <el-switch :model-value="row.is_active" :disabled="!canManage(row)" @change="toggleActive(row)" />
        </template>
      </el-table-column>
      <el-table-column label="Actions" width="220" align="right">
        <template #default="{ row }">
          <el-button size="small" circle :icon="Edit" :disabled="!canManage(row)" @click="openEditDialog(row)" />
          <el-button size="small" :icon="TrendCharts" @click="viewProgress(row)">Progress</el-button>
        </template>
      </el-table-column>
    </el-table>

    <el-pagination
      v-if="filteredUsers.length > pageSize"
      v-model:current-page="page"
      :page-size="pageSize"
      :total="filteredUsers.length"
      layout="total, prev, pager, next"
      class="users-pagination"
    />
  </div>

  <el-dialog v-model="dialogVisible" title="Edit user" width="420px">
    <el-form label-position="top">
      <el-form-item label="Email (sign-in, changed by the user)">
        <el-input :model-value="editingUser?.email" disabled />
      </el-form-item>
      <el-form-item label="Full name">
        <el-input v-model="form.full_name" />
      </el-form-item>
      <el-form-item label="Password">
        <el-checkbox v-model="form.send_reset">Email this user a password-reset link</el-checkbox>
      </el-form-item>
    </el-form>
    <template #footer>
      <el-button @click="dialogVisible = false">Cancel</el-button>
      <el-button type="primary" :loading="saving" @click="handleSave">Save</el-button>
    </template>
  </el-dialog>
</template>

<style scoped>
.users-toolbar {
  justify-content: space-between;
}

.users-search {
  width: 280px;
}

.count {
  margin-left: 4px;
  font-size: 11.5px;
  opacity: 0.65;
  font-variant-numeric: tabular-nums;
}

.member {
  display: flex;
  align-items: center;
  gap: 12px;
  min-width: 0;
}

.member__avatar {
  background: var(--brand-500);
  color: #fff;
  font-weight: 700;
  font-size: 13px;
  flex-shrink: 0;
}

.member__text {
  min-width: 0;
}

.member__name {
  font-weight: 600;
  color: var(--text-primary);
  display: flex;
  align-items: center;
  gap: 6px;
}

.member__you {
  font-size: 11px;
  font-weight: 600;
  color: var(--brand-600);
  background: var(--brand-50);
  border-radius: 999px;
  padding: 0 7px;
}

.member__email,
.muted {
  color: var(--text-secondary);
  font-size: 13px;
}

.member__email {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.users-pagination {
  margin-top: 16px;
}

:deep(.is-inactive) .member,
:deep(.is-inactive) .muted {
  opacity: 0.55;
}
</style>
