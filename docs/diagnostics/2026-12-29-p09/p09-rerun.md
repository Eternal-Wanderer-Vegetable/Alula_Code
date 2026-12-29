# P09 Windows 复跑明细

返回[阶段复核](p09-stage-exit.md)。在 Windows x64 构建核心后运行全量 Flutter 测试。按 JSON 报告中的 suiteID 关联用例，统计 testDone，除去 hidden 项并单列 skipped。下表只取 `app/test/parity_git_*_test.dart`，不重复统计 Rust、固定版或其他回归套件。

| 工作台及服务测试 | 通过 | 跳过 | 固定版 Node 夹具（独立复跑） |
| --- | ---: | ---: | --- |
| **GIT-01 · 5 文件** | **16** | **0** | 本轮无该行独立 cjs 文件 |
| [parity_git_01_discover_test.dart](../../../app/test/parity_git_01_discover_test.dart) | 2 | 0 | |
| [parity_git_01_probe_test.dart](../../../app/test/parity_git_01_probe_test.dart) | 6 | 0 | |
| [parity_git_01_refresh_test.dart](../../../app/test/parity_git_01_refresh_test.dart) | 4 | 0 | |
| [parity_git_01_repos_test.dart](../../../app/test/parity_git_01_repos_test.dart) | 2 | 0 | |
| [parity_git_01_trust_test.dart](../../../app/test/parity_git_01_trust_test.dart) | 2 | 0 | |
| **GIT-02 · 5 文件** | **19** | **0** | 本轮无该行独立 cjs 文件 |
| [parity_git_02_actions_test.dart](../../../app/test/parity_git_02_actions_test.dart) | 3 | 0 | |
| [parity_git_02_badge_test.dart](../../../app/test/parity_git_02_badge_test.dart) | 2 | 0 | |
| [parity_git_02_groups_test.dart](../../../app/test/parity_git_02_groups_test.dart) | 5 | 0 | |
| [parity_git_02_reveal_test.dart](../../../app/test/parity_git_02_reveal_test.dart) | 5 | 0 | |
| [parity_git_02_tree_test.dart](../../../app/test/parity_git_02_tree_test.dart) | 4 | 0 | |
| **GIT-03 · 6 文件** | **20** | **0** | 本轮无该行独立 cjs 文件 |
| [parity_git_03_batch_test.dart](../../../app/test/parity_git_03_batch_test.dart) | 5 | 0 | |
| [parity_git_03_file_test.dart](../../../app/test/parity_git_03_file_test.dart) | 4 | 0 | |
| [parity_git_03_hunk_test.dart](../../../app/test/parity_git_03_hunk_test.dart) | 2 | 0 | |
| [parity_git_03_lines_test.dart](../../../app/test/parity_git_03_lines_test.dart) | 3 | 0 | |
| [parity_git_03_special_test.dart](../../../app/test/parity_git_03_special_test.dart) | 3 | 0 | |
| [parity_git_03_unlines_test.dart](../../../app/test/parity_git_03_unlines_test.dart) | 3 | 0 | |
| **GIT-04 · 4 文件** | **11** | **0** | 本轮无该行独立 cjs 文件 |
| [parity_git_04_clean_test.dart](../../../app/test/parity_git_04_clean_test.dart) | 5 | 0 | |
| [parity_git_04_discard_test.dart](../../../app/test/parity_git_04_discard_test.dart) | 1 | 0 | |
| [parity_git_04_revert_test.dart](../../../app/test/parity_git_04_revert_test.dart) | 4 | 0 | |
| [parity_git_04_undo_test.dart](../../../app/test/parity_git_04_undo_test.dart) | 1 | 0 | |
| **GIT-05 · 9 文件** | **20** | **0** | 本轮无该行独立 cjs 文件 |
| [parity_git_05_amend_test.dart](../../../app/test/parity_git_05_amend_test.dart) | 2 | 0 | |
| [parity_git_05_commit_test.dart](../../../app/test/parity_git_05_commit_test.dart) | 3 | 0 | |
| [parity_git_05_editor_test.dart](../../../app/test/parity_git_05_editor_test.dart) | 2 | 0 | |
| [parity_git_05_empty_test.dart](../../../app/test/parity_git_05_empty_test.dart) | 2 | 0 | |
| [parity_git_05_hooks_test.dart](../../../app/test/parity_git_05_hooks_test.dart) | 2 | 0 | |
| [parity_git_05_input_test.dart](../../../app/test/parity_git_05_input_test.dart) | 3 | 0 | |
| [parity_git_05_signing_test.dart](../../../app/test/parity_git_05_signing_test.dart) | 1 | 0 | |
| [parity_git_05_smart_test.dart](../../../app/test/parity_git_05_smart_test.dart) | 2 | 0 | |
| [parity_git_05_template_test.dart](../../../app/test/parity_git_05_template_test.dart) | 3 | 0 | |
| **GIT-06 · 5 文件** | **15** | **0** | 本轮无该行独立 cjs 文件 |
| [parity_git_06_diff_test.dart](../../../app/test/parity_git_06_diff_test.dart) | 3 | 0 | |
| [parity_git_06_dirty_test.dart](../../../app/test/parity_git_06_dirty_test.dart) | 2 | 0 | |
| [parity_git_06_gutter_test.dart](../../../app/test/parity_git_06_gutter_test.dart) | 4 | 0 | |
| [parity_git_06_peek_test.dart](../../../app/test/parity_git_06_peek_test.dart) | 3 | 0 | |
| [parity_git_06_quick_test.dart](../../../app/test/parity_git_06_quick_test.dart) | 3 | 0 | |
| **GIT-07 · 6 文件** | **24** | **0** | 本轮无该行独立 cjs 文件 |
| [parity_git_07_compare_test.dart](../../../app/test/parity_git_07_compare_test.dart) | 3 | 0 | |
| [parity_git_07_details_test.dart](../../../app/test/parity_git_07_details_test.dart) | 4 | 0 | |
| [parity_git_07_filter_test.dart](../../../app/test/parity_git_07_filter_test.dart) | 6 | 0 | |
| [parity_git_07_graph_test.dart](../../../app/test/parity_git_07_graph_test.dart) | 4 | 0 | |
| [parity_git_07_history_test.dart](../../../app/test/parity_git_07_history_test.dart) | 4 | 0 | |
| [parity_git_07_multidiff_test.dart](../../../app/test/parity_git_07_multidiff_test.dart) | 3 | 0 | |
| **GIT-08 · 4 文件** | **13** | **0** | [file-timecompare](../../../tools/vscode-parity/fixtures/git-08/file-timecompare.cjs)、[file-timeline](../../../tools/vscode-parity/fixtures/git-08/file-timeline.cjs) |
| [parity_git_08_blame_test.dart](../../../app/test/parity_git_08_blame_test.dart) | 4 | 0 | |
| [parity_git_08_hover_test.dart](../../../app/test/parity_git_08_hover_test.dart) | 2 | 0 | |
| [parity_git_08_inline_test.dart](../../../app/test/parity_git_08_inline_test.dart) | 2 | 0 | |
| [parity_git_08_timeline_test.dart](../../../app/test/parity_git_08_timeline_test.dart) | 5 | 0 | |
| **GIT-09 · 9 文件** | **50** | **0** | [branch](../../../tools/vscode-parity/fixtures/git-09/branch.cjs)、[checkout](../../../tools/vscode-parity/fixtures/git-09/checkout.cjs)、[manage](../../../tools/vscode-parity/fixtures/git-09/manage.cjs)、[publish](../../../tools/vscode-parity/fixtures/git-09/publish.cjs)、[refs](../../../tools/vscode-parity/fixtures/git-09/refs.cjs)、[tags](../../../tools/vscode-parity/fixtures/git-09/tags.cjs) |
| [parity_git_09_branch_test.dart](../../../app/test/parity_git_09_branch_test.dart) | 4 | 0 | |
| [parity_git_09_checkout_test.dart](../../../app/test/parity_git_09_checkout_test.dart) | 5 | 0 | |
| [parity_git_09_manage_test.dart](../../../app/test/parity_git_09_manage_test.dart) | 7 | 0 | |
| [parity_git_09_manage_ui_test.dart](../../../app/test/parity_git_09_manage_ui_test.dart) | 7 | 0 | |
| [parity_git_09_publish_test.dart](../../../app/test/parity_git_09_publish_test.dart) | 5 | 0 | |
| [parity_git_09_publish_ui_test.dart](../../../app/test/parity_git_09_publish_ui_test.dart) | 9 | 0 | |
| [parity_git_09_refs_test.dart](../../../app/test/parity_git_09_refs_test.dart) | 3 | 0 | |
| [parity_git_09_tags_test.dart](../../../app/test/parity_git_09_tags_test.dart) | 5 | 0 | |
| [parity_git_09_tags_ui_test.dart](../../../app/test/parity_git_09_tags_ui_test.dart) | 5 | 0 | |
| **GIT-10 · 9 文件** | **65** | **0** | [merge](../../../tools/vscode-parity/fixtures/git-10/merge.cjs)、[operation](../../../tools/vscode-parity/fixtures/git-10/operation.cjs)、[pick](../../../tools/vscode-parity/fixtures/git-10/pick.cjs)、[rebase](../../../tools/vscode-parity/fixtures/git-10/rebase.cjs) |
| [parity_git_10_merge_test.dart](../../../app/test/parity_git_10_merge_test.dart) | 9 | 0 | |
| [parity_git_10_merge_ui_test.dart](../../../app/test/parity_git_10_merge_ui_test.dart) | 4 | 0 | |
| [parity_git_10_operation_actions_test.dart](../../../app/test/parity_git_10_operation_actions_test.dart) | 6 | 0 | |
| [parity_git_10_operation_test.dart](../../../app/test/parity_git_10_operation_test.dart) | 7 | 0 | |
| [parity_git_10_operation_ui_test.dart](../../../app/test/parity_git_10_operation_ui_test.dart) | 11 | 0 | |
| [parity_git_10_pick_test.dart](../../../app/test/parity_git_10_pick_test.dart) | 12 | 0 | |
| [parity_git_10_pick_ui_test.dart](../../../app/test/parity_git_10_pick_ui_test.dart) | 6 | 0 | |
| [parity_git_10_rebase_test.dart](../../../app/test/parity_git_10_rebase_test.dart) | 6 | 0 | |
| [parity_git_10_rebase_ui_test.dart](../../../app/test/parity_git_10_rebase_ui_test.dart) | 4 | 0 | |
| **GIT-11 · 8 文件** | **33** | **0** | [apply](../../../tools/vscode-parity/fixtures/git-11/apply.cjs)、[drop](../../../tools/vscode-parity/fixtures/git-11/drop.cjs)、[stash](../../../tools/vscode-parity/fixtures/git-11/stash.cjs)、[stashview](../../../tools/vscode-parity/fixtures/git-11/stashview.cjs) |
| [parity_git_11_apply_test.dart](../../../app/test/parity_git_11_apply_test.dart) | 8 | 0 | |
| [parity_git_11_apply_ui_test.dart](../../../app/test/parity_git_11_apply_ui_test.dart) | 1 | 0 | |
| [parity_git_11_drop_test.dart](../../../app/test/parity_git_11_drop_test.dart) | 4 | 0 | |
| [parity_git_11_drop_ui_test.dart](../../../app/test/parity_git_11_drop_ui_test.dart) | 2 | 0 | |
| [parity_git_11_stash_test.dart](../../../app/test/parity_git_11_stash_test.dart) | 8 | 0 | |
| [parity_git_11_stash_ui_test.dart](../../../app/test/parity_git_11_stash_ui_test.dart) | 5 | 0 | |
| [parity_git_11_stashview_test.dart](../../../app/test/parity_git_11_stashview_test.dart) | 4 | 0 | |
| [parity_git_11_stashview_ui_test.dart](../../../app/test/parity_git_11_stashview_ui_test.dart) | 1 | 0 | |
| **GIT-12 · 9 文件** | **45** | **0** | [migrate](../../../tools/vscode-parity/fixtures/git-12/migrate.cjs)、[openwork](../../../tools/vscode-parity/fixtures/git-12/openwork.cjs)、[removework](../../../tools/vscode-parity/fixtures/git-12/removework.cjs)、[worktree](../../../tools/vscode-parity/fixtures/git-12/worktree.cjs) |
| [parity_git_12_migrate_test.dart](../../../app/test/parity_git_12_migrate_test.dart) | 9 | 0 | |
| [parity_git_12_migrate_ui_test.dart](../../../app/test/parity_git_12_migrate_ui_test.dart) | 3 | 0 | |
| [parity_git_12_openwork_test.dart](../../../app/test/parity_git_12_openwork_test.dart) | 5 | 0 | |
| [parity_git_12_openwork_ui_test.dart](../../../app/test/parity_git_12_openwork_ui_test.dart) | 4 | 0 | |
| [parity_git_12_removework_test.dart](../../../app/test/parity_git_12_removework_test.dart) | 6 | 0 | |
| [parity_git_12_removework_ui_test.dart](../../../app/test/parity_git_12_removework_ui_test.dart) | 4 | 0 | |
| [parity_git_12_setup_test.dart](../../../app/test/parity_git_12_setup_test.dart) | 7 | 0 | |
| [parity_git_12_worktree_test.dart](../../../app/test/parity_git_12_worktree_test.dart) | 5 | 0 | |
| [parity_git_12_worktree_ui_test.dart](../../../app/test/parity_git_12_worktree_ui_test.dart) | 2 | 0 | |
| **GIT-13 · 19 文件** | **138** | **0** | [autofetch](../../../tools/vscode-parity/fixtures/git-13/autofetch.cjs)、[delref](../../../tools/vscode-parity/fixtures/git-13/delref.cjs)、[fetch](../../../tools/vscode-parity/fixtures/git-13/fetch.cjs)、[force](../../../tools/vscode-parity/fixtures/git-13/force.cjs)、[pull](../../../tools/vscode-parity/fixtures/git-13/pull.cjs)、[push](../../../tools/vscode-parity/fixtures/git-13/push.cjs)、[remote](../../../tools/vscode-parity/fixtures/git-13/remote.cjs)、[sync](../../../tools/vscode-parity/fixtures/git-13/sync.cjs) |
| [parity_git_13_autofetch_prompt_test.dart](../../../app/test/parity_git_13_autofetch_prompt_test.dart) | 6 | 0 | |
| [parity_git_13_autofetch_scheduler_test.dart](../../../app/test/parity_git_13_autofetch_scheduler_test.dart) | 7 | 0 | |
| [parity_git_13_autofetch_test.dart](../../../app/test/parity_git_13_autofetch_test.dart) | 6 | 0 | |
| [parity_git_13_autofetch_ui_test.dart](../../../app/test/parity_git_13_autofetch_ui_test.dart) | 4 | 0 | |
| [parity_git_13_delref_test.dart](../../../app/test/parity_git_13_delref_test.dart) | 9 | 0 | |
| [parity_git_13_delref_ui_test.dart](../../../app/test/parity_git_13_delref_ui_test.dart) | 7 | 0 | |
| [parity_git_13_fetch_test.dart](../../../app/test/parity_git_13_fetch_test.dart) | 5 | 0 | |
| [parity_git_13_fetch_ui_test.dart](../../../app/test/parity_git_13_fetch_ui_test.dart) | 3 | 0 | |
| [parity_git_13_force_test.dart](../../../app/test/parity_git_13_force_test.dart) | 10 | 0 | |
| [parity_git_13_force_ui_test.dart](../../../app/test/parity_git_13_force_ui_test.dart) | 6 | 0 | |
| [parity_git_13_pull_test.dart](../../../app/test/parity_git_13_pull_test.dart) | 14 | 0 | |
| [parity_git_13_pull_ui_test.dart](../../../app/test/parity_git_13_pull_ui_test.dart) | 6 | 0 | |
| [parity_git_13_push_test.dart](../../../app/test/parity_git_13_push_test.dart) | 11 | 0 | |
| [parity_git_13_push_ui_test.dart](../../../app/test/parity_git_13_push_ui_test.dart) | 6 | 0 | |
| [parity_git_13_remote_test.dart](../../../app/test/parity_git_13_remote_test.dart) | 7 | 0 | |
| [parity_git_13_remote_ui_test.dart](../../../app/test/parity_git_13_remote_ui_test.dart) | 4 | 0 | |
| [parity_git_13_sync_commit_ui_test.dart](../../../app/test/parity_git_13_sync_commit_ui_test.dart) | 5 | 0 | |
| [parity_git_13_sync_test.dart](../../../app/test/parity_git_13_sync_test.dart) | 14 | 0 | |
| [parity_git_13_sync_ui_test.dart](../../../app/test/parity_git_13_sync_ui_test.dart) | 8 | 0 | |
| **GIT-14 · 6 文件** | **33** | **0** | [askpass](../../../tools/vscode-parity/fixtures/git-14/askpass.cjs)、[https](../../../tools/vscode-parity/fixtures/git-14/https.cjs)、[ssh](../../../tools/vscode-parity/fixtures/git-14/ssh.cjs)、[terminal](../../../tools/vscode-parity/fixtures/git-14/terminal.cjs) |
| [parity_git_14_askpass_test.dart](../../../app/test/parity_git_14_askpass_test.dart) | 5 | 0 | |
| [parity_git_14_askpass_ui_test.dart](../../../app/test/parity_git_14_askpass_ui_test.dart) | 7 | 0 | |
| [parity_git_14_https_test.dart](../../../app/test/parity_git_14_https_test.dart) | 8 | 0 | |
| [parity_git_14_ssh_test.dart](../../../app/test/parity_git_14_ssh_test.dart) | 5 | 0 | |
| [parity_git_14_terminal_git_test.dart](../../../app/test/parity_git_14_terminal_git_test.dart) | 1 | 0 | |
| [parity_git_14_terminal_test.dart](../../../app/test/parity_git_14_terminal_test.dart) | 7 | 0 | |
| **GIT-15 · 13 文件** | **63** | **0** | [accept](../../../tools/vscode-parity/fixtures/git-15/accept.cjs)、[complete](../../../tools/vscode-parity/fixtures/git-15/complete.cjs)、[conflictdiff](../../../tools/vscode-parity/fixtures/git-15/conflictdiff.cjs)、[markers](../../../tools/vscode-parity/fixtures/git-15/markers.cjs)、[mergeeditor](../../../tools/vscode-parity/fixtures/git-15/mergeeditor.cjs) |
| [parity_git_15_accept_test.dart](../../../app/test/parity_git_15_accept_test.dart) | 5 | 0 | |
| [parity_git_15_accept_ui_test.dart](../../../app/test/parity_git_15_accept_ui_test.dart) | 4 | 0 | |
| [parity_git_15_complete_manual_test.dart](../../../app/test/parity_git_15_complete_manual_test.dart) | 4 | 0 | |
| [parity_git_15_complete_test.dart](../../../app/test/parity_git_15_complete_test.dart) | 6 | 0 | |
| [parity_git_15_complete_ui_test.dart](../../../app/test/parity_git_15_complete_ui_test.dart) | 7 | 0 | |
| [parity_git_15_conflictdiff_test.dart](../../../app/test/parity_git_15_conflictdiff_test.dart) | 5 | 0 | |
| [parity_git_15_conflictdiff_ui_test.dart](../../../app/test/parity_git_15_conflictdiff_ui_test.dart) | 4 | 0 | |
| [parity_git_15_decorations_test.dart](../../../app/test/parity_git_15_decorations_test.dart) | 4 | 0 | |
| [parity_git_15_markers_test.dart](../../../app/test/parity_git_15_markers_test.dart) | 8 | 0 | |
| [parity_git_15_markers_ui_test.dart](../../../app/test/parity_git_15_markers_ui_test.dart) | 2 | 0 | |
| [parity_git_15_mergeeditor_projection_test.dart](../../../app/test/parity_git_15_mergeeditor_projection_test.dart) | 3 | 0 | |
| [parity_git_15_mergeeditor_test.dart](../../../app/test/parity_git_15_mergeeditor_test.dart) | 6 | 0 | |
| [parity_git_15_mergeeditor_ui_test.dart](../../../app/test/parity_git_15_mergeeditor_ui_test.dart) | 5 | 0 | |
| **GIT-16 · 6 文件** | **37** | **0** | [afterclone](../../../tools/vscode-parity/fixtures/git-16/afterclone.cjs)、[clone](../../../tools/vscode-parity/fixtures/git-16/clone.cjs)、[cloneprogress](../../../tools/vscode-parity/fixtures/git-16/cloneprogress.cjs)、[init](../../../tools/vscode-parity/fixtures/git-16/init.cjs) |
| [parity_git_16_afterclone_test.dart](../../../app/test/parity_git_16_afterclone_test.dart) | 10 | 0 | |
| [parity_git_16_clone_test.dart](../../../app/test/parity_git_16_clone_test.dart) | 3 | 0 | |
| [parity_git_16_clone_ui_test.dart](../../../app/test/parity_git_16_clone_ui_test.dart) | 3 | 0 | |
| [parity_git_16_cloneprogress_ui_test.dart](../../../app/test/parity_git_16_cloneprogress_ui_test.dart) | 1 | 0 | |
| [parity_git_16_init_test.dart](../../../app/test/parity_git_16_init_test.dart) | 11 | 0 | |
| [parity_git_16_init_ui_test.dart](../../../app/test/parity_git_16_init_ui_test.dart) | 9 | 0 | |
| **GIT-17 · 7 文件** | **46** | **1** | [delete](../../../tools/vscode-parity/fixtures/git-17/delete.cjs)、[ignore](../../../tools/vscode-parity/fixtures/git-17/ignore.cjs)、[move](../../../tools/vscode-parity/fixtures/git-17/move.cjs) |
| [parity_git_17_delete_test.dart](../../../app/test/parity_git_17_delete_test.dart) | 4 | 0 | |
| [parity_git_17_delete_ui_test.dart](../../../app/test/parity_git_17_delete_ui_test.dart) | 6 | 0 | |
| [parity_git_17_ignore_menu_test.dart](../../../app/test/parity_git_17_ignore_menu_test.dart) | 6 | 0 | |
| [parity_git_17_ignore_test.dart](../../../app/test/parity_git_17_ignore_test.dart) | 11 | 1 | |
| [parity_git_17_ignore_ui_test.dart](../../../app/test/parity_git_17_ignore_ui_test.dart) | 6 | 0 | |
| [parity_git_17_move_test.dart](../../../app/test/parity_git_17_move_test.dart) | 8 | 0 | |
| [parity_git_17_move_ui_test.dart](../../../app/test/parity_git_17_move_ui_test.dart) | 5 | 0 | |
| **GIT-18 · 7 文件** | **29** | **0** | [gitlink](../../../tools/vscode-parity/fixtures/git-18/gitlink.cjs)、[limit](../../../tools/vscode-parity/fixtures/git-18/limit.cjs)、[submodule](../../../tools/vscode-parity/fixtures/git-18/submodule.cjs) |
| [parity_git_18_gitlink_test.dart](../../../app/test/parity_git_18_gitlink_test.dart) | 5 | 0 | |
| [parity_git_18_gitlink_ui_test.dart](../../../app/test/parity_git_18_gitlink_ui_test.dart) | 3 | 0 | |
| [parity_git_18_limit_status_test.dart](../../../app/test/parity_git_18_limit_status_test.dart) | 6 | 0 | |
| [parity_git_18_limit_ui_test.dart](../../../app/test/parity_git_18_limit_ui_test.dart) | 4 | 0 | |
| [parity_git_18_submodule_discovery_test.dart](../../../app/test/parity_git_18_submodule_discovery_test.dart) | 6 | 0 | |
| [parity_git_18_submodule_status_test.dart](../../../app/test/parity_git_18_submodule_status_test.dart) | 3 | 0 | |
| [parity_git_18_submodule_ui_test.dart](../../../app/test/parity_git_18_submodule_ui_test.dart) | 2 | 0 | |
| **GIT-19 · 5 文件** | **31** | **0** | [ghpublish](../../../tools/vscode-parity/fixtures/git-19/ghpublish.cjs)、[github](../../../tools/vscode-parity/fixtures/git-19/github.cjs)、[link](../../../tools/vscode-parity/fixtures/git-19/link.cjs)、[picker](../../../tools/vscode-parity/fixtures/git-19/picker.cjs) |
| [parity_git_19_ghpublish_test.dart](../../../app/test/parity_git_19_ghpublish_test.dart) | 9 | 0 | |
| [parity_git_19_github_test.dart](../../../app/test/parity_git_19_github_test.dart) | 8 | 0 | |
| [parity_git_19_link_test.dart](../../../app/test/parity_git_19_link_test.dart) | 2 | 0 | |
| [parity_git_19_picker_live_test.dart](../../../app/test/parity_git_19_picker_live_test.dart) | 1 | 0 | |
| [parity_git_19_picker_test.dart](../../../app/test/parity_git_19_picker_test.dart) | 11 | 0 | |
| **GIT-20 · 5 文件** | **17** | **0** | [interrupt](../../../tools/vscode-parity/fixtures/git-20/interrupt.cjs) |
| [parity_git_20_interrupt_test.dart](../../../app/test/parity_git_20_interrupt_test.dart) | 10 | 0 | |
| [parity_git_20_interrupt_ui_test.dart](../../../app/test/parity_git_20_interrupt_ui_test.dart) | 1 | 0 | |
| [parity_git_20_lock_test.dart](../../../app/test/parity_git_20_lock_test.dart) | 2 | 0 | |
| [parity_git_20_output_test.dart](../../../app/test/parity_git_20_output_test.dart) | 3 | 0 | |
| [parity_git_20_runner_test.dart](../../../app/test/parity_git_20_runner_test.dart) | 1 | 0 | |
