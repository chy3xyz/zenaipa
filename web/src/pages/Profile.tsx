import { createSignal, Show } from 'solid-js';

import {
  changePassword,
  sendVerification,
  toApiError,
  updateProfile,
} from '#ui/api';
import { FormField, PageHeader, TabPanel, Tabs, useFeedback } from '#ui/components';
import { useAuth } from '#ui/hooks';
import { formatDateTime } from '#ui/utils';

type ProfileTab = 'overview' | 'profile' | 'security';

const PROFILE_TABS = [
  { id: 'overview', label: '账号信息' },
  { id: 'profile', label: '编辑资料' },
  { id: 'security', label: '安全设置' },
] as const;

function Profile() {
  const feedback = useFeedback();
  const [auth, actions] = useAuth();
  const user = () => auth.user;
  const [tab, setTab] = createSignal<ProfileTab>('overview');

  const [name, setName] = createSignal(user()?.name ?? '');
  const [email, setEmail] = createSignal(user()?.email ?? '');
  const [profileError, setProfileError] = createSignal<string | null>(null);
  const [profileSaving, setProfileSaving] = createSignal(false);

  const [oldPassword, setOldPassword] = createSignal('');
  const [newPassword, setNewPassword] = createSignal('');
  const [confirm, setConfirm] = createSignal('');
  const [pwError, setPwError] = createSignal<string | null>(null);
  const [pwSaving, setPwSaving] = createSignal(false);

  const [verifySending, setVerifySending] = createSignal(false);

  const onSaveProfile = async (e: SubmitEvent) => {
    e.preventDefault();
    if (profileSaving()) return;
    setProfileSaving(true);
    setProfileError(null);
    try {
      const fresh = await updateProfile({
        name: name().trim(),
        email: email().trim(),
      });
      actions.setCurrentUser(fresh);
      feedback.show('资料已保存', 'success');
    } catch (err) {
      setProfileError(toApiError(err).message);
    } finally {
      setProfileSaving(false);
    }
  };

  const onChangePassword = async (e: SubmitEvent) => {
    e.preventDefault();
    if (pwSaving()) return;
    if (newPassword() !== confirm()) {
      setPwError('两次输入的新密码不一致');
      return;
    }
    setPwSaving(true);
    setPwError(null);
    try {
      await changePassword({ old_password: oldPassword(), new_password: newPassword() });
      setOldPassword('');
      setNewPassword('');
      setConfirm('');
      feedback.show('密码已更新', 'success');
    } catch (err) {
      setPwError(toApiError(err).message);
    } finally {
      setPwSaving(false);
    }
  };

  const onSendVerification = async () => {
    if (verifySending()) return;
    setVerifySending(true);
    try {
      await sendVerification();
      feedback.show('验证邮件已发送，请查收邮箱。', 'success');
    } catch (err) {
      feedback.show(toApiError(err).message, 'error');
    } finally {
      setVerifySending(false);
    }
  };

  const tabs = () =>
    PROFILE_TABS.map((item) =>
      item.id === 'security' && !user()?.verified ? { ...item, badge: '未验证' } : item,
    );

  return (
    <div class="mx-auto max-w-3xl space-y-5">
      <PageHeader title="个人资料" description="查看账号信息，并分别维护资料与登录安全。" />

      <Show when={!user()?.verified}>
        <div role="alert" class="alert alert-warning py-2 text-sm">
          <span>邮箱尚未验证，部分功能可能受限。</span>
          <button
            type="button"
            class="btn btn-sm btn-warning"
            disabled={verifySending()}
            onClick={() => {
              setTab('security');
              void onSendVerification();
            }}
          >
            {verifySending() ? '发送中…' : '发送验证邮件'}
          </button>
        </div>
      </Show>

      <section class="rounded-box border border-base-300 bg-base-100 p-5 shadow-sm">
        <div class="flex flex-wrap items-center gap-4">
          <div class="avatar placeholder">
            <div class="w-16 rounded-full bg-primary text-primary-content">
              <span class="text-2xl font-semibold">{(user()?.name ?? '?').slice(0, 1)}</span>
            </div>
          </div>
          <div class="min-w-0 flex-1">
            <p class="truncate text-lg font-semibold">{user()?.name}</p>
            <p class="truncate text-sm text-base-content/60">{user()?.email}</p>
            <div class="mt-2 flex flex-wrap gap-2">
              <span class={`badge badge-sm ${user()?.admin ? 'badge-primary' : 'badge-ghost'}`}>
                {user()?.admin ? '管理员' : '用户'}
              </span>
              <span class={`badge badge-sm ${user()?.verified ? 'badge-success' : 'badge-outline'}`}>
                {user()?.verified ? '邮箱已验证' : '邮箱未验证'}
              </span>
            </div>
          </div>
        </div>
      </section>

      <Tabs items={tabs()} value={tab()} onChange={setTab} ariaLabel="个人资料分区" />

      <TabPanel id="overview" active={tab() === 'overview'}>
        <section class="rounded-box border border-base-300 bg-base-100 p-5 shadow-sm">
          <h3 class="text-base font-semibold">账号信息</h3>
          <p class="mt-1 text-sm text-base-content/55">这些字段由系统维护，不能在此直接修改。</p>
          <dl class="mt-4 divide-y divide-base-200 text-sm">
            <div class="flex items-center justify-between gap-4 py-2.5">
              <dt class="text-base-content/60">用户 ID</dt>
              <dd class="font-mono tabular-nums">{user()?.id}</dd>
            </div>
            <div class="flex items-center justify-between gap-4 py-2.5">
              <dt class="text-base-content/60">租户 ID</dt>
              <dd class="font-mono tabular-nums">{user()?.tenant_id}</dd>
            </div>
            <div class="flex items-center justify-between gap-4 py-2.5">
              <dt class="text-base-content/60">角色</dt>
              <dd>{user()?.admin ? '管理员' : '用户'}</dd>
            </div>
            <div class="flex items-center justify-between gap-4 py-2.5">
              <dt class="text-base-content/60">验证状态</dt>
              <dd>{user()?.verified ? '已验证' : '未验证'}</dd>
            </div>
            <div class="flex items-center justify-between gap-4 py-2.5">
              <dt class="text-base-content/60">注册时间</dt>
              <dd>{formatDateTime(user()?.created_at ?? 0)}</dd>
            </div>
            <div class="flex items-center justify-between gap-4 py-2.5">
              <dt class="text-base-content/60">更新时间</dt>
              <dd>{formatDateTime(user()?.updated_at ?? 0)}</dd>
            </div>
          </dl>
        </section>
      </TabPanel>

      <TabPanel id="profile" active={tab() === 'profile'}>
        <form onSubmit={onSaveProfile} class="rounded-box border border-base-300 bg-base-100 p-5 shadow-sm">
          <h3 class="text-base font-semibold">编辑资料</h3>
          <p class="mt-1 text-sm text-base-content/55">更新显示名称和登录邮箱。</p>
          <div class="mt-4 space-y-3">
            <Show when={profileError()}>
              <div role="alert" class="alert alert-error py-2 text-sm">
                {profileError()}
              </div>
            </Show>
            <FormField label="姓名" required>
              <input
                type="text"
                class="input input-bordered w-full"
                value={name()}
                onInput={(e) => setName(e.currentTarget.value)}
                required
              />
            </FormField>
            <FormField label="邮箱" required>
              <input
                type="email"
                class="input input-bordered w-full"
                value={email()}
                onInput={(e) => setEmail(e.currentTarget.value)}
                required
              />
            </FormField>
            <div class="flex justify-end pt-1">
              <button type="submit" class="btn btn-primary" disabled={profileSaving()}>
                {profileSaving() ? '保存中…' : '保存资料'}
              </button>
            </div>
          </div>
        </form>
      </TabPanel>

      <TabPanel id="security" active={tab() === 'security'}>
        <div class="space-y-4">
          <section class="rounded-box border border-base-300 bg-base-100 p-5 shadow-sm">
            <h3 class="text-base font-semibold">邮箱验证</h3>
            <p class="mt-1 text-sm text-base-content/55">
              {user()?.verified ? '当前邮箱已经验证。' : '验证邮箱后可使用完整账号能力。'}
            </p>
            <div class="mt-4 flex flex-wrap items-center justify-between gap-3">
              <span class={`badge ${user()?.verified ? 'badge-success' : 'badge-warning'}`}>
                {user()?.verified ? '已验证' : '未验证'}
              </span>
              <Show when={!user()?.verified}>
                <button type="button" class="btn btn-outline btn-sm" disabled={verifySending()} onClick={onSendVerification}>
                  {verifySending() ? '发送中…' : '发送验证邮件'}
                </button>
              </Show>
            </div>
          </section>

          <form onSubmit={onChangePassword} class="rounded-box border border-base-300 bg-base-100 p-5 shadow-sm">
            <h3 class="text-base font-semibold">修改密码</h3>
            <p class="mt-1 text-sm text-base-content/55">更新后需要使用新密码登录。</p>
            <div class="mt-4 space-y-3">
              <Show when={pwError()}>
                <div role="alert" class="alert alert-error py-2 text-sm">
                  {pwError()}
                </div>
              </Show>
              <FormField label="当前密码" required>
                <input
                  type="password"
                  class="input input-bordered w-full"
                  autocomplete="current-password"
                  value={oldPassword()}
                  onInput={(e) => setOldPassword(e.currentTarget.value)}
                  required
                />
              </FormField>
              <FormField label="新密码" required hint="至少 8 位">
                <input
                  type="password"
                  class="input input-bordered w-full"
                  autocomplete="new-password"
                  value={newPassword()}
                  onInput={(e) => setNewPassword(e.currentTarget.value)}
                  minlength={8}
                  required
                />
              </FormField>
              <FormField label="确认新密码" required>
                <input
                  type="password"
                  class="input input-bordered w-full"
                  autocomplete="new-password"
                  value={confirm()}
                  onInput={(e) => setConfirm(e.currentTarget.value)}
                  minlength={8}
                  required
                />
              </FormField>
              <div class="flex justify-end pt-1">
                <button type="submit" class="btn btn-primary" disabled={pwSaving()}>
                  {pwSaving() ? '提交中…' : '更新密码'}
                </button>
              </div>
            </div>
          </form>
        </div>
      </TabPanel>
    </div>
  );
}

export default Profile;
