import type { JSX } from 'solid-js';

function AuthLayout(props: { children?: JSX.Element }) {
  return (
    <div class="flex min-h-screen items-center justify-center bg-base-200 p-4">
      <div class="w-full max-w-md space-y-4">
        <div class="text-center">
          <p class="text-lg font-semibold tracking-tight">Zenaipa</p>
          <p class="text-sm text-base-content/55">管理后台</p>
        </div>
        {props.children}
      </div>
    </div>
  );
}

export default AuthLayout;
