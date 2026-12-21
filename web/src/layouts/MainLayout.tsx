import { A, useLocation } from '@solidjs/router';
import { For, Show, createEffect, createMemo, createSignal, onCleanup, onMount, type JSX } from 'solid-js';

import {
  deleteNotification,
  listNotifications,
  markAllRead,
  markRead,
  unreadCount,
  type NotificationItem,
} from '#ui/api';
import { useFeedback } from '#ui/components';
import {
  IconAudit,
  IconBell,
  IconChat,
  IconDashboard,
  IconFiles,
  IconLogout,
  IconMail,
  IconMenu,
  IconMoon,
  IconProfile,
  IconSpark,
  IconSun,
  IconTasks,
  IconTenants,
  IconUsers,
} from '#ui/components/icons';
import { ROUTE_PATH } from '#ui/constants';
import { NAV_ITEMS } from '#ui/constants/nav';
import { useAuth } from '#ui/hooks';
import { formatDateTime } from '#ui/utils';

const NAV_LINK_CLASS =
  'flex items-center gap-2.5 rounded-lg px-3 py-2 text-sm text-base-content/80 hover:bg-base-300 hover:text-base-content [&.active]:bg-primary [&.active]:text-primary-content [&.active]:shadow-sm';

const NAV_ICONS: Record<string, (props: { class?: string }) => JSX.Element> = {
  [ROUTE_PATH.dashboard]: IconDashboard,
  [ROUTE_PATH.users]: IconUsers,
  [ROUTE_PATH.aiChat]: IconChat,
  [ROUTE_PATH.aiAdmin]: IconSpark,
  [ROUTE_PATH.auditLogs]: IconAudit,
  [ROUTE_PATH.mailTemplates]: IconMail,
  [ROUTE_PATH.tasks]: IconTasks,
  [ROUTE_PATH.tenants]: IconTenants,
  [ROUTE_PATH.files]: IconFiles,
  [ROUTE_PATH.profile]: IconProfile,
};

function NotificationBell() {
  const feedback = useFeedback();
  const [open, setOpen] = createSignal(false);
  const [unread, setUnread] = createSignal(0);
  const [items, setItems] = createSignal<NotificationItem[]>([]);

  const refresh = async () => {
    try {
      const [count, result] = await Promise.all([unreadCount(), listNotifications(1, 8)]);
      setUnread(count);
      setItems(result.list);
    } catch {
      // keep previous state on transient errors
    }
  };

  onMount(() => {
    void refresh();
    const timer = window.setInterval(() => void refresh(), 30_000);
    onCleanup(() => window.clearInterval(timer));
  });

  const onMarkRead = async (id: number) => {
    try {
      await markRead(id);
      await refresh();
    } catch (err) {
      feedback.show(toMessage(err), 'error');
    }
  };

  const onMarkAll = async () => {
    try {
      await markAllRead();
      await refresh();
    } catch (err) {
      feedback.show(toMessage(err), 'error');
    }
  };

  const onDelete = async (id: number) => {
    try {
      await deleteNotification(id);
      await refresh();
    } catch (err) {
      feedback.show(toMessage(err), 'error');
    }
  };

  return (
    <div class="relative">
      <button
        type="button"
        class="btn btn-ghost btn-circle btn-sm relative"
        onClick={() => {
          setOpen(!open());
          if (!open()) void refresh();
        }}
        aria-label="通知"
      >
        <IconBell />
        <Show when={unread() > 0}>
          <span class="badge badge-error badge-xs absolute -top-0.5 -right-0.5">
            {unread() > 99 ? '99+' : unread()}
          </span>
        </Show>
      </button>

      <Show when={open()}>
        <div class="absolute right-0 z-50 mt-2 w-80 rounded-box border border-base-300 bg-base-100 shadow-xl">
          <div class="flex items-center justify-between border-b border-base-300 px-3 py-2">
            <span class="text-sm font-semibold">通知</span>
            <button type="button" class="btn btn-ghost btn-xs" onClick={onMarkAll}>
              全部已读
            </button>
          </div>
          <div class="max-h-80 overflow-y-auto">
            <Show
              when={items().length > 0}
              fallback={<p class="px-3 py-6 text-center text-sm text-base-content/50">暂无通知</p>}
            >
              <For each={items()}>
                {(item) => (
                  <div class={`border-b border-base-200 px-3 py-2 ${item.read ? 'opacity-60' : ''}`}>
                    <div class="flex items-start justify-between gap-2">
                      <div class="min-w-0">
                        <p class="truncate text-sm font-medium">{item.title}</p>
                        <p class="truncate text-xs text-base-content/60">{item.body}</p>
                        <p class="mt-0.5 text-xs text-base-content/40">{formatDateTime(item.created_at)}</p>
                      </div>
                      <div class="flex shrink-0 gap-1">
                        <Show when={!item.read}>
                          <button type="button" class="btn btn-ghost btn-xs" onClick={() => onMarkRead(item.id)}>
                            已读
                          </button>
                        </Show>
                        <button type="button" class="btn btn-ghost btn-xs text-error" onClick={() => onDelete(item.id)}>
                          删除
                        </button>
                      </div>
                    </div>
                  </div>
                )}
              </For>
            </Show>
          </div>
        </div>
      </Show>
    </div>
  );
}

function toMessage(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

function preferredDark(): boolean {
  const saved = localStorage.getItem('zenaipa.theme');
  if (saved === 'dark' || saved === 'light') return saved === 'dark';
  return window.matchMedia('(prefers-color-scheme: dark)').matches;
}

function SidebarNav(props: { admin?: boolean; onNavigate?: () => void }) {
  return (
    <nav class="flex-1 space-y-1 overflow-y-auto p-3">
      <For each={NAV_ITEMS}>
        {(item) => {
          const Icon = NAV_ICONS[item.href] ?? IconProfile;
          return (
            <Show when={!item.adminOnly || props.admin}>
              <A href={item.href} class={NAV_LINK_CLASS} activeClass="active" onClick={() => props.onNavigate?.()}>
                <Icon class="h-4 w-4 shrink-0" />
                {item.label}
              </A>
            </Show>
          );
        }}
      </For>
    </nav>
  );
}

function MainLayout(props: { children?: JSX.Element }) {
  const [auth, actions] = useAuth();
  const location = useLocation();
  const [dark, setDark] = createSignal(preferredDark());
  const [navOpen, setNavOpen] = createSignal(false);

  createEffect(() => {
    document.documentElement.setAttribute('data-theme', dark() ? 'dark' : 'light');
    localStorage.setItem('zenaipa.theme', dark() ? 'dark' : 'light');
  });

  const toggleTheme = () => setDark((d) => !d);
  const currentTitle = createMemo(() => {
    const match = NAV_ITEMS.find((item) => location.pathname === item.href || location.pathname.startsWith(`${item.href}/`));
    return match?.label ?? '管理后台';
  });

  return (
    <div class="flex h-screen overflow-hidden bg-base-200/60">
      <aside class="hidden w-60 shrink-0 flex-col border-r border-base-300 bg-base-100 md:flex">
        <div class="flex h-16 items-center gap-2 border-b border-base-300 px-4">
          <span class="flex h-8 w-8 items-center justify-center rounded-lg bg-primary text-sm font-bold text-primary-content">
            Z
          </span>
          <div>
            <p class="text-sm font-semibold leading-none">Zenaipa</p>
            <p class="mt-1 text-xs text-base-content/50">管理后台</p>
          </div>
        </div>
        <SidebarNav admin={auth.user?.admin} />
        <div class="border-t border-base-300 p-3">
          <button type="button" class="btn btn-ghost btn-sm w-full justify-start gap-2" onClick={() => actions.logout()}>
            <IconLogout />
            退出登录
          </button>
        </div>
      </aside>

      <Show when={navOpen()}>
        <div class="fixed inset-0 z-40 md:hidden">
          <button type="button" class="absolute inset-0 bg-neutral/40" aria-label="关闭菜单" onClick={() => setNavOpen(false)} />
          <aside class="relative flex h-full w-64 flex-col bg-base-100 shadow-xl">
            <div class="flex h-16 items-center gap-2 border-b border-base-300 px-4">
              <span class="flex h-8 w-8 items-center justify-center rounded-lg bg-primary text-sm font-bold text-primary-content">
                Z
              </span>
              <span class="text-sm font-semibold">Zenaipa</span>
            </div>
            <SidebarNav admin={auth.user?.admin} onNavigate={() => setNavOpen(false)} />
            <div class="border-t border-base-300 p-3">
              <button type="button" class="btn btn-ghost btn-sm w-full justify-start gap-2" onClick={() => actions.logout()}>
                <IconLogout />
                退出登录
              </button>
            </div>
          </aside>
        </div>
      </Show>

      <div class="flex min-w-0 flex-1 flex-col overflow-hidden">
        <header class="flex h-16 items-center justify-between gap-3 border-b border-base-300 bg-base-100 px-4 md:px-6">
          <div class="flex min-w-0 items-center gap-2">
            <button type="button" class="btn btn-ghost btn-sm btn-square md:hidden" aria-label="打开菜单" onClick={() => setNavOpen(true)}>
              <IconMenu />
            </button>
            <h1 class="truncate text-base font-semibold">{currentTitle()}</h1>
          </div>
          <div class="flex items-center gap-2 text-sm text-base-content/70 md:gap-3">
            <NotificationBell />
            <button type="button" class="btn btn-ghost btn-xs btn-square" onClick={toggleTheme} aria-label="切换主题">
              {dark() ? <IconMoon /> : <IconSun />}
            </button>
            <A href={ROUTE_PATH.profile} class="flex items-center gap-2 rounded-full py-1 pr-1 pl-2 hover:bg-base-200">
              <span class="hidden max-w-28 truncate sm:inline">{auth.user?.name ?? '-'}</span>
              <span class="flex h-8 w-8 items-center justify-center rounded-full bg-primary/15 text-xs font-semibold text-primary">
                {(auth.user?.name ?? '?').slice(0, 1)}
              </span>
            </A>
          </div>
        </header>
        <main class="flex-1 overflow-y-auto p-4 md:p-6">{props.children}</main>
      </div>
    </div>
  );
}

export default MainLayout;
