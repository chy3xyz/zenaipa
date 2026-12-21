import { fireEvent, render, screen } from '@solidjs/testing-library';
import { createSignal } from 'solid-js';
import { describe, expect, it } from 'vitest';

import { TabPanel, Tabs } from './Tabs';

describe('Tabs', () => {
  it('marks the active tab and switches on click', () => {
    const Harness = () => {
      const [tab, setTab] = createSignal<'profile' | 'security'>('profile');
      return (
        <>
          <Tabs
            items={[
              { id: 'profile', label: '编辑资料' },
              { id: 'security', label: '安全设置', badge: '未验证' },
            ]}
            value={tab()}
            onChange={setTab}
          />
          <TabPanel id="profile" active={tab() === 'profile'}>
            资料表单
          </TabPanel>
          <TabPanel id="security" active={tab() === 'security'}>
            密码表单
          </TabPanel>
        </>
      );
    };

    render(() => <Harness />);
    expect(screen.getByRole('tab', { name: '编辑资料' })).toHaveAttribute('aria-selected', 'true');
    expect(screen.getByText('资料表单')).toBeVisible();
    expect(screen.getByText('密码表单')).not.toBeVisible();

    fireEvent.click(screen.getByRole('tab', { name: /安全设置/ }));
    expect(screen.getByRole('tab', { name: /安全设置/ })).toHaveAttribute('aria-selected', 'true');
    expect(screen.getByText('密码表单')).toBeVisible();
    expect(screen.getByText('未验证')).toBeTruthy();
  });
});
