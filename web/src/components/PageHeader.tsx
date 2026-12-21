import { Show, type JSX } from 'solid-js';

interface PageHeaderProps {
  title: string;
  description?: string;
  extra?: JSX.Element;
}

/** 页面标题行：标题、说明与右侧动作。 */
export function PageHeader(props: PageHeaderProps) {
  return (
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h2 class="text-xl font-semibold tracking-tight">{props.title}</h2>
        <Show when={props.description}>
          <p class="mt-1 text-sm text-base-content/60">{props.description}</p>
        </Show>
      </div>
      <Show when={props.extra}>
        <div class="flex items-center gap-2">{props.extra}</div>
      </Show>
    </div>
  );
}
