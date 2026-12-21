import { For, type JSX } from 'solid-js';

export interface TabItem<T extends string = string> {
  id: T;
  label: string;
  badge?: string;
}

interface TabsProps<T extends string> {
  items: readonly TabItem<T>[];
  value: T;
  onChange: (id: T) => void;
  ariaLabel?: string;
  size?: 'sm' | 'md';
}

/** daisyUI 5 `tabs-box` 分组切换。多表单页用它拆开并列卡片。 */
export function Tabs<T extends string>(props: TabsProps<T>): JSX.Element {
  const sizeClass = () => (props.size === 'sm' ? 'tabs-sm' : '');
  return (
    <div role="tablist" aria-label={props.ariaLabel ?? '分区'} class={`tabs tabs-box ${sizeClass()}`}>
      <For each={props.items}>
        {(item) => {
          const selected = () => props.value === item.id;
          return (
            <button
              type="button"
              role="tab"
              id={`tab-${item.id}`}
              aria-selected={selected()}
              aria-controls={`panel-${item.id}`}
              class={`tab ${selected() ? 'tab-active' : ''}`}
              onClick={() => props.onChange(item.id)}
            >
              {item.label}
              {item.badge ? <span class="badge badge-warning badge-xs ml-1">{item.badge}</span> : null}
            </button>
          );
        }}
      </For>
    </div>
  );
}

export function TabPanel(props: { id: string; active: boolean; children?: JSX.Element }) {
  return (
    <div
      role="tabpanel"
      id={`panel-${props.id}`}
      aria-labelledby={`tab-${props.id}`}
      hidden={!props.active}
      class={props.active ? 'block' : 'hidden'}
    >
      {props.children}
    </div>
  );
}
