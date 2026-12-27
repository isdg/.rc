//! One tree of facts about this machine: who runs what, where, since when.
//! Every fact has a path, `isg-darwin-sigma/agent/lab-120/state`.

pub mod agent;
pub mod collect;
pub mod job;
pub mod machine;
pub mod patch;
pub mod run;
pub mod status;
pub mod tmux;
pub mod tree;
pub mod worktree;
