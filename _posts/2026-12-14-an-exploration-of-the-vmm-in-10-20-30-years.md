---
title: "An exploration of the VMM in 10, 20 and 30 years"
audio: true
og_image: /assets/img/posts/2026-12-14-vmm-banner.png
description: "An exploration, not a prediction: what a virtual machine monitor could look like in 2036, 2046 and 2056, built around three responsibilities that every era of virtualisation has carried."
---

<div class="quote-with-photo quote-with-photo--photo-lead" markdown="1">

<div class="quote-row" markdown="1">

<figure class="quote-photo">
  <img src="/assets/img/posts/2026-12-14-grace-hopper-1978.jpg" width="782" height="410" alt="Black-and-white photograph of Grace Hopper in her naval uniform, arms folded, standing in front of the cabinets of a DEC PDP-11 computer, with tape reels on top and a badge reading You're the Boss.">
</figure>

> "The most dangerous phrase in the language is, 'We've always done it this way.'"
>
> — Rear Admiral Grace Hopper

</div>

<p class="quote-credit">Grace Hopper in her office in Washington DC, 1978. Photo: <a href="https://commons.wikimedia.org/wiki/File:Grace_Murray_Hopper,_in_her_office_in_Washington_DC,_1978,_%C2%A9Lynn_Gilbert.jpg">Lynn Gilbert</a>, <a href="https://creativecommons.org/licenses/by-sa/4.0/">CC BY-SA 4.0</a>, cropped.</p>

</div>

What would a virtual machine monitor look like if it were ten years ahead of everything we have today? What about twenty years ahead? Thirty?

I have been turning this question over for a while, and this post is my exploration of it. **It is not a prediction.** Nobody in 1996 would have predicted 2026, and I will not pretend to do better. What I can do is follow a few ideas as far as they go, say where I am more and less sure, and show where I think they could break.

## 🤔 The limits of prediction

A look back at 1996 and 2006 shows how badly the field's own experts would have guessed. In 1996, Java had just promised "write once, run anywhere", VMware did not exist yet, and virtualisation was widely seen as a mainframe idea whose time had passed, until the [Disco paper](#source-disco) revived it in 1997. In 2006, [VT-x](#source-intel-sdm) was a year old and [EC2](#source-ec2) had just launched. Nobody then saw per-function microVMs, GPUs taking over the datacenter, or AI agents as a main consumer of compute.

So my method changes with the distance. At ten years, I talk about specific technologies, and at twenty, about structure. At thirty, I mostly talk about what cannot change, and then sketch a few scenarios. My confidence drops at each step, and I say so.

A few words, in case they are new:

- A **[VMM](#source-popek-goldberg)** (virtual machine monitor) is the program that runs a virtual machine. [Firecracker](#source-firecracker), [QEMU](#source-qemu), [gVisor](#source-gvisor) and [Cloud Hypervisor](#source-cloud-hypervisor) are VMMs.
- The **[TCB](#source-orange-book)** (trusted computing base) is all the code you must trust for isolation to hold. Less code means fewer places for a bug to hide.
- An **[ISA](#source-amdahl-s360)** is an instruction set architecture, such as x86-64, Arm or [RISC-V](#source-riscv).
- **[CoW](#source-tenex)** means copy-on-write, a technique that shares memory until someone changes it and then copies only the page that changed.

## 🧵 The thread through all three horizons

Whatever the technology, I think every era of virtualisation has carried the same three responsibilities:

1. **Separate the logical from the physical.** The program should not care which machine it is on.
2. **Isolate the untrusted from the trusted.** Whatever runs inside must not be able to hurt what runs outside.
3. **Make state outlive its substrate.** The running thing can be paused, copied and moved, and it survives the hardware it started on.

These three responsibilities are the spine of the post. Each horizon below carries them out with the tools of its time.

## 🚀 2036: a much better VM

My thesis for 2036 is that a VMM ten years ahead is *not* a faster QEMU, because it changes what a [VM](#source-popek-goldberg) is. Today's VMMs mostly optimise for booting a computer. The workloads I expect to matter next are AI agents, reinforcement-learning environments, functions and confidential inference, and they need to **branch a running world**, which means copying a running VM and letting each copy go its own way. The VM becomes a cheap, forkable, verifiable object, closer to a Unix process, which you can fork in a blink, than to a server you boot and babysit.

I think that VMM differs from today's in seven ways.

**It is control plane only.** The VMM sets up and manages the VM (the control plane), and it never handles the guest's reads and writes to disks and networks (the data path). Guest I/O goes straight to hardware that gives each VM its own share of a device, such as [SR-IOV](#source-pcisig) or [Scalable IOV](#source-intel-siov) devices, [vDPA](#source-vdpa), or the queues of a [DPU](#source-dpu), a network card with processors of its own. Where no such hardware exists, guest I/O goes to small worker processes, one per device. After setup, no guest I/O passes through the VMM process.

**It has no legacy devices and no emulation in the TCB.** Today, a VMM emulates the parts of a PC that a guest looks for at boot, such as [PCI](#source-pcisig) device discovery, [ACPI](#source-acpi) tables, the [PIT](#source-intel-8254), [RTC](#source-rtc) and i8042 chips, and firmware. The VMM of 2036 emulates none of them. Guests boot straight into a kernel, or skip the operating system entirely for function workloads, as [Hyperlight](#source-hyperlight) does. The device model is a small, formally specified shared-memory protocol that starts from virtio, the device interface that today's microVMs already use. The code that parses virtio's descriptors and rings is the part I would verify first, with proofs in the style of [Verus](#source-verus), because that code reads input that the guest controls, and VM escapes, bugs that let a guest take over its host, tend to start there.

**It assumes mutual distrust.** The guest does not trust the host, so it runs on confidential-computing hardware (Intel [TDX](#source-intel-tdx), AMD [SEV-SNP](#source-amd-sev-snp) or Arm [CCA](#source-arm-cca)) that keeps its memory unreadable to the host. The host does not trust the guest either. The host's Linux kernel also gives up its control over guest memory to a small verified hypervisor that runs underneath it, which is how [pKVM](#source-pkvm) (protected [KVM](#source-kivity-kvm)) already works on Android. That design matters because today a guest's isolation depends on all of KVM and a general-purpose host kernel, which together make a large TCB.

**Snapshot, fork and replay are the primitive, not a feature.** This is the one I am most excited about.

- *Fork* is a copy-on-write clone of a running VM, including CPU, device and accelerator state, in microseconds.
- *Branch* means every VM is a timeline you can commit to and roll back, like git for machine state.
- *Replay* is a deterministic mode that reproduces a run exactly, for debugging, forensics and reinforcement learning.

A concrete use case is to fork an agent's environment a thousand times, let each branch explore, keep the winner and throw away the rest. I have not seen anyone offer that as one cheap, clean primitive today. [Forking an agent, step by step](#forking-an-agent-step-by-step) describes what it would take.

**Memory is semantic.** Balloons, the guest drivers through which a host takes memory back from a guest, are a 2008 idea. If the guest tells the VMM what each page holds (page cache, anonymous memory, a zero page or an immutable image page), the VMM can share immutable pages between VMs, push cold pages out to [CXL](#source-cxl)-attached or remote memory, and turn live migration into a remap instead of a copy. Sharing has one catch, which I want to be honest about. Read-only pages shared between *different* trust domains are not safe from cache side channels, because Flush+Reload, an attack that times how fast a shared page loads to learn whether another program has just used it, works on exactly such pages. So sharing has to stay inside one trust domain unless the hardware isolates the cache between domains.

**Accelerators are first-class.** Today, a GPU is either passed through whole to one VM or sliced between VMs, and neither way lets the VMM snapshot or migrate the GPU's state. A VMM ahead of its time would checkpoint, fork and migrate GPU contexts the way it does CPU state. NVIDIA's `cuda-checkpoint` tool, which moves a process's GPU state into host memory so that [CRIU](#source-criu) can save the whole process, is an early step in that direction.

**Exits are programmable and the API is capability-based.** Small verified programs in the style of [eBPF](#source-ebpf) attach to VM exits, the moments when the guest hands control to the hypervisor, so a policy or a trace changes without a VMM rebuild. In a capability-based API, a VM is an unforgeable handle, and the program that holds it grants the VM each device, memory region and network connection explicitly, so the VM has no ambient authority, meaning no access that nobody handed to it.

### Forking an agent, step by step

Take an AI agent that is halfway through a hard task. It lives inside a VM with a shell, a browser, some half-edited files and a few hundred megabytes of warm memory. Right now it has to pick one next move. If the move is wrong, today's options are to undo it by hand or to start over from the beginning. With fork, there is a third option, which is to try every candidate move at once. Here is how it works:

1. **Freeze a moment.** The VMM captures the VM's CPU registers, memory, device state and disk as one consistent snapshot, at a moment when no I/O is in flight.
2. **Fork it a thousand times.** Each branch is a copy-on-write (CoW) clone, so all branches share every page until one of them writes. The cost of a branch is only the pages it changes. As an illustration, take a 4 GiB VM where each branch touches 50 MiB of memory. A thousand copies would be about 4 TiB, but a thousand copy-on-write branches are about 50 GiB.
3. **Let them diverge.** Each branch gets a different instruction, a different random seed, or a different sampled answer from the model, and they all run in parallel.
4. **Score them.** Tests pass or fail, a reward function returns a number, or a judge model compares results.
5. **Keep the winner, drop the rest.** The winning branch is committed as the new starting point. Dropping a losing branch costs almost nothing, because the VMM only releases the memory pages that branch changed.

The result is search with undo. The agent can try a thousand futures from *this exact moment* instead of replaying each one from the start, which is the same idea as backtracking in a puzzle solver, applied to a whole machine.

Six problems make fork hard, and I think they are why no product has made it routine yet:

- **A copy of a machine is not a new machine.** Every branch wakes up with the same random-number state, the same generated IDs and the same network identity. Two clones that generate the same "random" key share a secret that each believes is its own, and two clones that hand out the same "unique" ID break any data keyed on that ID. The guest has to be told "you were just forked, reseed yourself", which is what VM generation IDs exist for. [Firecracker's snapshot documentation](#source-firecracker-snapshot) has a section on exactly this duplicate-state problem. My book, [microVMs from Scratch](#source-microvm-book), goes into this in detail in section 5.6.5, "Shared secrets in clones of one snapshot". It follows the VM generation ID from the VMM, which writes a new 16-byte ID on every restore, to the guest kernel's driver, which reseeds its random-number generator, with the Firecracker and Linux code on the page (fourth edition).
- **The outside world does not fork.** If a branch sends an email, charges a card or pushes to a repository, no VM rollback takes it back. So a branch's side effects must not leave the VM directly. They go through the capability-based API described above, which holds them back, proxies them or simulates them while the branch is still a candidate, and releases them only for the winner. Idempotency, the property that doing something twice has the same effect as doing it once, makes that release safe. If every effect carries a unique key, the VMM can release the winner's effects, and retry them after a failure, without anything happening twice. A key created before the fork is a trap, because every clone inherits it, so branches that diverge afterwards would send different effects under one key. Each branch needs a key of its own.
- **Live connections cannot be shared.** A thousand clones cannot all keep one [TCP](#source-rfc9293) connection to the same server. As my [teleport experiment]({% post_url 2026-11-20-teleporting-a-running-counter-across-cpus %}) found, live network connections are the hard part of moving running state, and forking multiplies the problem.
- **Time jumps.** A restored guest's clock resumes where it stopped, so it is behind the real time by the length of the pause, which is seconds for a quick fork and a whole day for a snapshot restored a day later. Timers inside the guest still fire after the right intervals, because they count on the guest's own clock. The checks that break are the ones that compare the guest's date with a date from outside, such as a [TLS](#source-rfc8446) certificate's expiry. Cloud Hypervisor advances the guest's clock on restore, whereas Firecracker does so only when the restore request asks for it. My book, [microVMs from Scratch](#source-microvm-book), measures this in section 5.6.3.2, "A guest program across a snapshot and a restore", where a guest's clock moves 0.1 seconds while more than half a second passes on the host.
- **The VM is the cheap part.** Forking in microseconds does not help if every branch then makes its own model calls. A thousand branches means a thousand times the tokens, so the real cost moves from the machine to the model. Forking pays off when the environment's steps are slow, risky or hard to undo.
- **GPU state does not fork yet.** If the agent holds state on an accelerator, the fork has to carry that state too, which is the open problem described under "Accelerators are first-class" above.

The primitive that agents need is therefore *copy the VM, give each copy its own identity, and hold each copy's effects on the world until it wins.* Parts of it exist today. Firecracker can snapshot and restore a VM, and sandbox products such as [CodeSandbox](#source-codesandbox) and [E2B](#source-e2b) fork running microVMs with their memory. [rr](#source-rr), a debugger that records a Linux program, replays it identically every time, even backwards. I think the remaining work is to combine these parts into one cheap, safe operation.

### My rough guesses for the numbers

These are guesses to make the idea concrete, not measurements.

| Metric | Today (best in class, roughly) | A 2036 target |
| --- | --- | --- |
| Cold boot to guest userspace | about 125 ms (Firecracker class) | you do not cold boot |
| Restore from snapshot | milliseconds | under 100 µs |
| Fork a running VM | not a real primitive | under 50 µs, CoW |
| VMM memory per VM | a few MiB | under 1 MiB |
| Steady-state exits to VMM userspace | frequent | close to zero |
| Unverified code a guest can reach | 100k+ lines (VMM, KVM, host kernel) | under 10k lines, verified |
| VMs per host | thousands | 100k+, from templates |

### Objections to my own thesis

- **You cannot get ten years ahead in software alone.** Half of this waits on hardware, such as CXL memory pooling, Scalable IOV, confidential GPUs and cheaper VM transitions. The real lead comes from hardware, kernel and VMM designed together, which is why AWS (Nitro), Apple and Google (pKVM) have a structural advantage over anyone who ships only a VMM.
- **Almost every piece already exists somewhere.** Hyperlight, pKVM and crosvm's sandboxing join the snapshot, fork and replay tools listed above. The ten-year gap is integration, which means making fork, replay and verified isolation one coherent primitive instead of six research projects.
- **Determinism and speed fight each other.** Exact replay of a guest with several [vCPUs](#source-kvm-api) has to record the order of every access to shared memory, which costs real overhead. rr, for example, runs the program it records on a single core. So replay has to be a mode that you switch on, not a default.

If I were building it with a team, I would start with fork plus deterministic replay for single-vCPU guests with no operating system, aimed at agent sandboxes. That starting point is the narrowest wedge where today's tools are weakest and demand is growing fastest, and it does not wait for any hardware that has not shipped.

### Moving a workload between ISAs

The question that pulled me into this topic was whether a workload on x86-64 could move to RISC-V and then to Arm.

For an unmodified VM, the answer is no, because machine state is shaped by its ISA all the way down, from the registers and page tables to the interrupt controller and the guest kernel's own pointer graph. There are three honest options:

1. **Migrate into emulation.** The destination runs the guest under binary translation. Emulation works for any guest, and an emulated machine's state is plain data, so after the first hop the later hops are easy. The price is slow emulation until the next reboot.
2. **Migrate a guest built to be portable.** Research systems such as [Popcorn Linux](#source-popcorn) and [HEXO](#source-hexo) compile one source program for several ISAs, lay out its memory identically on each, and move it only at safepoints, places in the code where the compiler has recorded how to translate the program's state. This approach is practical for unikernels, programs built into one image with only the operating-system parts they need, and for functions. For a full Linux guest, it is impractical, because the guest kernel's own state is the part that nothing can translate. Research on this approach has continued since 2019. [H-Container](#source-h-container) (2022) recompiles the machine code of unmodified Linux containers for each ISA, so that a container can move between ISAs. [Unifico](#source-unifico) (2024) compiles x86-64 and Arm binaries with the same stack layout, so that a thread can move without its stack being rewritten. Neither moves a guest kernel, so the limit for a full Linux guest stands.
3. **Move the workload, not the machine.** Checkpoint the application at the runtime level and restore it in a fresh native VM at the destination. The guest kernel never moves.

The third option, moving the workload, is the most likely to prevail, with emulation as the fallback. The cleanest portable unit for it already exists in **WebAssembly** ([Wasm](#source-wasm-spec)). The principle is that *state is canonical, and code is a cache.* The thing that moves is ISA-neutral state (memory, globals, tables and handles), whereas native code is a per-ISA cache, compiled on arrival and thrown away on departure. A VM today ties the two together, because its code *is* part of its state.

However, today's Wasm is not quite there. Its call stack lives in the engine's native frames, which belong to one ISA, and relaxed [SIMD](#source-flynn-simd), a set of Wasm vector instructions, may return different results on different ISAs. Shared-memory threads make a consistent snapshot hard, and file and socket handles are bound to one host. One technique works today, which is to pause only between events, when the stack is empty, so that the state that matters is memory plus handles. My experiment used that technique to move a running counter from x86 to Arm to RISC-V and back, and I wrote it up in [Teleporting a running counter across x86, Arm and RISC-V]({% post_url 2026-11-20-teleporting-a-running-counter-across-cpus %}). It also shows where this approach stops. Native processes do not make the same trip, and a live TCP connection is hard to move, because it has a second half on the other machine that cannot move with the program.

The hardest open piece for 2036 is **accelerator state.** For CPU state, the techniques above are known, even though no product combines them yet. The valuable state in AI workloads sits on the GPU, and nobody has a vendor-neutral model of GPU state that can be checkpointed. I think whoever builds such a model owns the decade.

### The unit: a cell

If I had to name the 2036 object, I would call it a **cell**, which is arch-neutral state (immutable and mutable memory regions, the call stack saved as plain data, a capability table and accelerator state) plus a disposable per-ISA code cache. Every operation on a cell, whether spawn, fork, commit, roll back, replay or migrate, is a transform of its state. The ISA becomes a placement detail, like which rack the cell sits in.

A rack is already a placement detail. The scheduler picks one by price, free capacity and distance to the data, and the program cannot tell which rack it landed on. The scheduler can also change its mind later and move the workload, and nothing in the program has to change. The ISA does not work like that today, because it is fixed when the software is built. A container image is built for one architecture, and a multi-arch image only delays the choice until deployment, after which the choice holds for the container's whole life. A VM snapshot is tied even more tightly, because it holds x86 or Arm register state and machine code, so it can resume only on the ISA that wrote it.

A cell turns the ISA into a decision that is made late and can be remade, because nothing in its state names an ISA. Its memory has the same layout on every CPU. Its call stack is saved as plain data, in which each frame records a function, a position inside that function and the values of its locals, instead of the return addresses and register contents that a native stack holds. Machine code is the only part that depends on the ISA, and a cell does not carry it. Each host keeps a code cache keyed by the hash of a module and the host's ISA, so a cell that arrives on an Arm host finds Arm code for its modules already compiled, or the host compiles that code once and keeps it for the next cell. A platform can also compile its popular templates for every ISA ahead of time, so that even the first arrival finds its code in the cache.

Moving a cell from one ISA to another then takes four steps:

1. Run the cell to a safe point, a place where all of its state is in the neutral form, and pause it.
2. Copy its state to the target host.
3. Look up the code for the target ISA in that host's cache, or compile it.
4. Rebuild a native stack from the saved frames, and resume.

My [teleport experiment]({% post_url 2026-11-20-teleporting-a-running-counter-across-cpus %}) ran a small version of these steps with one shortcut. It paused only when the stack was empty, so step 4 had nothing to rebuild. A cell needs an engine that can also save a stack that is in use. Research compilers such as [Wanco](#source-wanco) already do this for Wasm, by adding checkpointing code when they compile and writing snapshots in a format that does not depend on the CPU, and Unifico, described above, attacks the same problem for native code by giving every ISA the same stack layout.

When these steps work, the scheduler can choose an ISA the same way it chooses a rack, and it can remake that choice at any time. The agent session below moves to Arm because the spot price dropped, and it could move back to x86 when that price rises, or to a RISC-V host that sits next to its data. Each move costs a copy of the cell's state plus, at worst, one compile, which is small next to a session that runs for hours.

The comparison with racks has limits, and the first one applies to racks as well. Racks differ, because some have GPUs and some have faster networks, and schedulers already weigh those differences. ISAs differ in speed, so the scheduler weighs the speed of each ISA in the same way. The second limit is that anything that lets the ISA show through to the program breaks the property. Native libraries, inline assembly and instructions whose results vary by CPU all let the ISA show through. Examples of such instructions are Wasm's relaxed SIMD and the floating-point instructions whose [NaN](#source-ieee754) results have a bit pattern that varies by CPU. A cell must either exclude these or run in a mode that fixes their results on every ISA, and Wasm already defines one, its [deterministic profile](#source-wasm-det). The last limit is accelerator state, which, as described above, has no vendor-neutral form yet, so a cell that holds GPU state can move only to the same kind of GPU.

A day in the life of one agent session could run like this:

1. Spawn the cell from a warm template.
2. Fork a thousand branches, and keep the winner as the next template.
3. Migrate the cell to Arm because the spot price dropped.
4. After an incident, replay the exact timeline on a RISC-V box.
5. Tear the cell down.

Whole-OS VMs, which run a complete operating system, remain the home of software that needs one, such as existing applications, desktops and kernel development, much as mainframes still run banks' core systems today. New workloads, especially short-lived agent sessions, start as cells instead. QEMU survives as the compatibility and emulation tier.

## 🫥 2046: the VM disappears

At twenty years, I give up on naming technologies and look for structure. The most likely outcome is that the VMM, as a distinct kind of software, dissolves into the hardware below it and the compiler above it. The part that remains is a state fabric, meaning computation that is persistent, versioned and isolated by construction, and always flowing to wherever energy, data and latency are cheapest.

I see six shifts that point that way:

1. **Isolation becomes one primitive at every size.** Hardware capabilities, pointers that carry their own bounds and permissions and that the CPU checks on every use (the [CHERI](#source-cheri) lineage), make VM, process, function and object boundaries the same mechanism, from 64 bytes to a rack. A hypervisor then becomes the holder of the root capability, from which every other capability is derived.

   Today, each size of boundary has its own mechanism. A VM is isolated by a second level of page tables ([EPT](#source-intel-sdm) on Intel, stage-2 tables on Arm), and a process is isolated by its own page tables. A function or an object inside a process has no hardware boundary at all, only the checks that its language or runtime makes. The hardware mechanisms are expensive to cross, because crossing them means switching page tables and often losing cached address translations, so code that does not trust its neighbour gets its own process or VM instead of a function call. A capability moves the check from the address space to the pointer. Code can touch memory only through a capability that covers it, which names a range of bytes and the permissions on it, such as read, write or execute. The check that keeps one VM out of another is then the same check that keeps one library out of another library's buffer, and it costs a pointer check instead of an address-space switch. Code cannot forge a capability. It can only derive a new one from a capability it already holds, with the same or fewer rights, so all authority forms a tree. The hypervisor holds the root, which covers all memory and devices, and gives cells narrower capabilities, which the cells narrow again for their own parts. Because the hardware checks every access, the hypervisor stops enforcing isolation itself, and its work shrinks to deciding which cell gets which capability and revoking capabilities when a cell must lose them. Arm's [Morello](#source-morello) prototype board, released in 2022, already runs CHERI on an Arm CPU.

2. **Migration becomes the steady state.** [Cells](#the-unit-a-cell) follow electricity price, carbon, users,
latency and data. The scheduler optimises joules and bytes moved, not CPU utilisation, because moving data costs more energy than computing on it.

   Today, a VM is placed once and moved only for a reason, such as host maintenance or a failing disk, and each live migration is an event that operators plan. In 2046, a cell moves by default, many times in its life, whenever the scheduler finds a cheaper place for it. The cheapest place changes during the day. Electricity prices follow solar and wind output, the grid's carbon intensity changes with them, and users wake and sleep across time zones. The scheduler measures cost in energy. It compares the energy that running the cell at a new site would save with the energy that moving the cell's state there would cost, and it moves the cell only when the saving is larger. Moving data is the expensive part. Mark Horowitz's [ISSCC 2014 figures](#source-horowitz) put a 32-bit read from [DRAM](#source-dennard-dram) at about 640 pJ and a 32-bit floating-point multiply at about 3.7 pJ, which is a ratio of more than 150, and sending the same bytes across a network costs more again. A cell that works on a large dataset therefore stays next to that data, whereas a cell with little state follows cheap power. CPU utilisation stops being the goal, because an idle core next to the data can cost less energy than a busy core that the data has to travel to.

3. **The ISA stops mattering, and even a single instruction becomes too low-level a unit to move.** CPUs are a minority next to neural processing units ([NPUs](#source-npu)), [analogue in-memory accelerators](#source-sebastian-imc) and [photonic accelerators](#source-shastri-photonics). The portable layer is a description of the computation at the level of data flow and tensors, an intermediate representation ([IR](#source-mlir)) plus state, which a compiler lowers for each kind of hardware. The accelerator portability problem gets solved by moving the abstraction up, not by virtualising each new device better.

   Moving a cell between CPUs works because every CPU runs the same kind of program, a sequence of instructions that read and write registers and memory, so code for one ISA can be recompiled for another, and the recompiled code can read the state that the original code left in memory. An NPU, an analogue in-memory accelerator or a photonic chip does not run that kind of program. It computes on an array of units that, for example, multiply a matrix in one pass, and its state is the contents of that array and its buffers, not a set of registers and an instruction pointer. At that point, saving instructions and registers and translating them is the wrong approach, because no instruction-level state exists to translate. What can move is the computation one level higher, which is the graph of operations on tensors plus the current values of those tensors. Machine-learning compilers already work at this level. A model written in [StableHLO](#source-stablehlo) or [ONNX](#source-onnx) describes operations on tensors without naming the hardware, and a compiler lowers that description for a GPU, a [TPU](#source-tpu) or a CPU. A 2046 cell that holds such a graph and its tensors moves from a GPU to an NPU the way a 2036 cell moves from x86 to Arm, with the state copied and the code for the new device compiled on arrival. This approach makes no assumption about what an accelerator looks like in 2046. Even the GPU may by then look nothing like today's GPU, and devices that do not exist yet will keep their state in forms of their own. A layer that virtualises a device has to be rebuilt each time the hardware changes shape, whereas a graph of tensor operations describes the computation rather than the device, so it stays valid when the hardware changes, and only the compiler that lowers it has to learn the new shape.

4. **Orthogonal persistence finally wins.** When memory and storage merge into one fabric, a program's running state and its saved state are the same thing. "Checkpoint" stops being a word, because a checkpoint is a special step that copies running state somewhere safe, and there is nothing left to copy when the state is always safe already. Fork and rollback are pointers into history.

   Today, a program keeps two copies of everything that matters. One copy is in DRAM, which is fast and loses its contents when the power goes, and the other is on disk, persisted in a different format. The program spends code and time converting between the two, through file formats, serialisation and database writes. Orthogonal persistence means that whether data survives is independent of, or orthogonal to, what the data is and how the program uses it. Every object survives without the program asking, so the program keeps one copy and converts nothing. The hardware for this is byte-addressable persistent memory, which the CPU reads and writes with ordinary loads and stores and which keeps its contents without power. Intel shipped such memory as Optane DC Persistent Memory in 2019 and discontinued it in 2022, and CXL, the interconnect that attaches memory to CPUs over [PCIe](#source-pcisig), now lets memory of this kind sit on a fabric that several machines share. If that fabric keeps old versions instead of overwriting them, as a copy-on-write file system such as [ZFS](#source-openzfs) keeps snapshots, then each version of a cell's state is a set of pages reached through one pointer. Forking a cell copies that pointer, and rolling a cell back returns it to an older pointer, and neither operation copies any data.

5. **The whole stack is proven, not just tested.** If attackers find bugs at machine speed, only verified TCBs survive hostile multi-tenancy. AI-driven proof could make it affordable to verify the chain from hardware design to compiler to migration. Side channels get closed by formal non-interference in hardware, not by patches. A side channel leaks a secret through *how* a computer runs, such as how long something takes or which cache lines are warm, so two VMs on one chip can learn about each other without any software bug. Today, we find each leak, as with Spectre, and then patch around it, usually after the damage and at a cost in speed. Non-interference is a property you can prove, which says that nothing one domain does can change anything another domain can observe, timing included. If hardware is designed so that this property is proven, for example by partitioning caches and treating time as part of the contract, as the time-protection research does, then the whole class of leaks is ruled out instead of fixed one by one.

6. **The main customer is AI, and the main purpose is containment.** Agents spawn enormous numbers of cells. The control plane's core features become capability budgets, provable sandboxes, tamper-evident audit history and hardware kill switches.

   Today, a person wrote or chose most of the code that runs in a VM and answers for it, and the main threat is an attacker from outside. In 2046, agents generate and run most code, many at once and faster than any person can review, so the threat model includes the workload itself doing more than its owner intended. Containment therefore means limiting what a cell can do, not only keeping it apart from its neighbours. Each of the four features does part of that work:
   - A **capability budget** limits how much compute, network and money a cell may spend and which outside services it may call. A cell can pass on only part of its budget to the cells it spawns, by the same derivation rule as in item 1, so a runaway chain of agents can never spend more than the first agent was given.
   - A **provable sandbox** is one whose isolation is proved, as item 5 describes, so the platform can run generated code that nobody has reviewed.
   - A **tamper-evident audit history** records every action a cell takes, such as each use of a capability, in an append-only log built as a Merkle tree, the structure that [Certificate Transparency](#source-rfc6962) uses for web certificates. Each node in the tree holds a hash of the nodes below it, so the root hash covers every entry, and the hardware signs each new root. [Bitcoin](#source-bitcoin) protects its history with a similar structure, a chain of blocks that each hold the root of a Merkle tree, but it has no trusted signer and relies on proof-of-work instead, whereas this log has the hardware to sign its roots. Changing a past entry changes the root, which then no longer matches any signed root, so the change is detected. An auditor can also check that one action is in the log, or that a later log only extends an earlier one, without reading the whole log.
   - A **hardware kill switch** stops a cell, or a whole tree of cells, by revoking its root capability in hardware, so the stop works even if all the software above it is compromised.

None of these ideas is new, because each one existed decades ago and is only now becoming affordable. IBM's System/38 and AS/400 compiled applications to a machine-independent interface, and IBM moved its customers from one processor family to another in the 1990s without recompiling their applications, which is *code is a cache* in a product that shipped thirty years ago. The Burroughs B5000, KeyKOS and [EROS](#source-eros) had hardware capabilities and orthogonal persistence. Smalltalk images held a whole running world as portable state. 2046, in my picture, is these ideas winning once hardware, verification and economics catch up.

## 🛡️ 2056: the guarantee layer

At thirty years, specific technology forecasts carry almost no information. So instead I name the limits that cannot change, and then sketch possible scenarios.

### Limits that do not change

- **Indirection is here to stay.** Wheeler's "another level of indirection" will still be how you separate logical from physical. Virtualisation stops being a product and becomes a law of system design.

  Indirection means that a program refers to a resource through a name, and a separate layer translates the name into the real resource each time the program uses it, so the program never holds the real location. A VM is built from indirection. The guest's "physical" addresses are names that the hypervisor's page tables translate into real memory, its vCPUs are names for host threads that run on whichever core is free, and its devices are names for whatever the VMM connects them to. Because the program holds only names, the resources behind them can be moved, shared, replaced or revoked while the program runs, and the program never notices. The products that provide this layer change, from VMware to KVM to Firecracker, but any system that moves, shares or revokes resources under a running program needs it, so the technique outlasts every product built on it. Every exploration in this post relies on it. A cell's state is mapped to whichever ISA's code runs it, migration remaps a cell to another site, a capability maps to memory that the hypervisor can revoke, and a fork is a new mapping onto pages that already exist. Over thirty years, the layer moves between the hardware, the compiler and the scheduler, but it never goes away.


- **Rice's theorem still holds.** You cannot decide, in general, what an arbitrary program will do. Verification can prove properties of the isolation boundary, the *box* around a program, but never of everything that might run inside it. The more capable the occupant, the more the box matters.

  [Rice's theorem](#source-rice), proved by Henry Rice in 1953, states that every non-trivial semantic property of programs is undecidable. A semantic property depends only on the behaviour that a program computes, not on its syntax, so "never writes outside this buffer" and "never exceeds its budget" are semantic properties, whereas "contains no inline assembly" is a syntactic one. A property is non-trivial if some programs have it and others lack it. The theorem therefore rules out any analyser that terminates on every program and correctly reports whether the program has such a property. Practical analysers, such as type checkers and abstract interpreters, give up completeness instead, and reject some programs that do have the property. The theorem does not rule out a proof about one fixed program, because checking a given proof is decidable even though finding one is not in general. The isolation boundary is one fixed program, a small trusted computing base (TCB), so it can be verified once. The theorem it needs is a confinement property of the boundary, which states that for every guest, the guest's reads and writes stay inside the resources it was granted. The proof treats the guest's instructions as arbitrary, adversarial input to the boundary's transition relation, so it quantifies over all guests without deciding any semantic property of any one guest. The integrity and confidentiality proofs of the [seL4](#source-sel4) microkernel work this way, and they hold for any code that runs at user level. Code that agents generate makes properties of the occupant harder to establish, because any general analysis of it must be incomplete and the code changes faster than anyone can review it, whereas a proof about the box does not depend on the occupant and keeps its full strength.

- **The speed of light does not move.** If compute spreads off the planet, live migration and coherence, which keeps copies of state identical in several places, break down. The Moon is about 1.3 seconds away one way, and Mars is 3 to 22 minutes away. State has to replicate asynchronously and merge, using data types built to merge concurrent changes without conflicts ([CRDTs](#source-shapiro-crdt)), and *where* a computation runs matters again.

  Both mechanisms break because both need answers from the other side before they can continue. Live migration ends by pausing the VM, copying the last pages it changed and resuming it on the target, and the target must confirm that it has every page before the source lets go. Over a link to the Moon, that confirmation alone takes a round trip of about 2.6 seconds, so the pause lasts seconds instead of milliseconds. Coherence is worse, because every write must wait until the other copies confirm it, so every write costs at least one round trip, which is 2.6 seconds to the Moon and between 6 and 44 minutes to Mars. Better engineering cannot shorten these delays, because distance and the speed of light set them. The only alternative is to let each site write to its own copy at once and merge the copies later. Concurrent writes then conflict, and CRDTs resolve those conflicts by design. A CRDT's merge gives the same result whatever order the changes arrive in and however often each one arrives, so every copy ends in the same state. A counter, for example, keeps one slot per site, each site increments only its own slot, and the total is the sum of the slots. Because asking another planet for data takes minutes, a computation has to run where its data and its users are, and the scheduler has to weigh light-time as well as energy. The same limit already applies on Earth, where light in optical fibre travels at about two-thirds of its speed in a vacuum, so the one-way trip between London and Sydney takes at least about 85 ms.

- **Energy per operation and per bit moved stays the binding constraint.** Every computation turns electricity into heat, and a chip, a rack or a datacenter can only shed so much heat, so power is what limits how much computing you can do in one place. There is even a physical floor, [Landauer's principle](#source-landauer), which says that erasing one bit must give off a minimum amount of heat, although real chips sit far above it. For software, the sharper point is that moving data costs far more energy than computing on it, because fetching a value from main memory or across a network takes many times the energy of doing arithmetic on it. That gap is the reason behind the 2046 scheduler that optimises for joules and bytes moved, and the gap does not close.

### Four scenarios, which will blend

- **A. Utility.** Compute is as invisible as electricity. Virtualisation becomes like voltage regulation, which is essential and everywhere, and which most people never think about. This is my baseline. It does not mean the work disappears. Electricity is invisible to almost everyone, and yet power engineers and grid operators are still essential to every utility, because everything else depends on electricity staying up and safe. I expect virtualisation to follow the same path. Fewer people would notice it, and the people who build and run it would be specialists working on a layer that everything above relies on. That is a good place for someone starting out to be, because the hard problems (isolation, verification, moving state safely) do not go away when the layer becomes invisible.
- **B. Containment.** AI systems are far more capable than today's, and the isolation layer becomes *critical infrastructure*, regulated like nuclear containment, with formally verified boxes, physical tripwires, hardware-enforced budgets and independent audit. The question changes from "how fast can we fork?" to "can we prove this cannot get out?"
- **C. Substrate shift.** Most computing no longer runs on the classic von Neumann machines, the stored-program design of today's CPUs, but on [neuromorphic](#source-mead-neuromorphic), analogue in-memory or photonic hardware. The thing that gets virtualised is often a running model, its weights plus activations plus memory. Snapshot, fork, migrate and replay then apply to *cognitive* processes. "Fork an agent mid-thought" is the 2056 version of "live-migrate a VM", and it raises governance questions today's VMMs never faced.
- **D. Fragmentation.** Geopolitical silicon silos harden, and portability layers become diplomatic infrastructure, in the form of treaties that let computation cross borders.

## 🗺️ The arc

| Horizon | What the VMM is | How I feel about it |
| --- | --- | --- |
| 2026 | Software that emulates a computer | It is here |
| 2036 | A control plane that forks, replays and migrates portable state | Fairly confident |
| 2046 | A property of the fabric: isolated, persistent, portable, provable | Medium to low |
| 2056 | The guarantee layer: proof that a computation is where it should be, does only what it may, and can be stopped | Low, so treat as scenarios |

## 💥 Events that could break this picture

| If this happens | Then |
| --- | --- |
| Silicon splits along national lines | The arch-neutral layer speeds up, because portability across incompatible silicon becomes strategic |
| Hyperscalers lock it down | The state fabric exists, but it is proprietary per cloud, and nothing flows between them |
| An energy shock | The timeline moves forward, and joule-aware placement becomes mandatory |
| Verification does not scale | Isolation stays coarse and hardware-heavy, and the VM boundary survives as the trusted wall |
| AI designs the hardware | Substrate diversity grows faster than any IR can standardise |

I would also watch two open problems. The first is **who governs the Wasm successor**, which decides whether this becomes an open ecosystem or three hyperscaler silos. The second is **verification at scale**, because proving a 10,000-line hypervisor is plausible, whereas proving device protocols, [JIT](#source-aycock-jit) compilers and the migration transform is harder.

## 🧭 The takeaway

Nobody can predict how virtualisation will be implemented in thirty years, but its three responsibilities have not changed in sixty. Every era of virtualisation, from IBM's [CP-67](#source-creasy-cp67) in the late 1960s to the microVMs of today, has separated the logical from the physical, isolated the untrusted from the trusted, and let state outlive the hardware it runs on. In 2056, those responsibilities remain, with one difference that changes their weight, which is that the untrusted program inside the box may be more capable than the people who built the box. Isolation and verification therefore outlast any particular VMM, and the skills that carry across all three horizons are the semantics of state, capability-based isolation and formal verification.

Those stakes make this, in my view, the most exciting time to work on the VMM since VMware first virtualised x86 in the late 1990s. Every hard problem in this post is open right now, and each one has a first step small enough for one engineer to take this year. You can fork an agent's VM in milliseconds and measure what breaks, write a checkpoint format for accelerator state, move a running Wasm module from x86 to RISC-V, or prove that a virtio parser rejects every malformed descriptor. The people who solve these problems will build the layer that decides what AI is allowed to touch, where computation runs, and what survives when the hardware underneath it changes. My teleport experiment started as a counter in a toy program, and it crossed three ISAs. The next thirty years start with experiments of exactly that size.

I would love to hear where you think this is wrong. Which piece would you bet against?

> Point-in-time (December 2026): this is an exploration of ideas, not a forecast. Numbers are rough guesses, product and project names are examples, and the 2046 and 2056 sections are scenarios. Treat anything beyond 2036 as a story, not a plan.

## 🔗 Sources

### Papers and books

- {: #source-shapiro-crdt} Marc Shapiro, Nuno Preguiça, Carlos Baquero and Marek Zawirski, [Conflict-free Replicated Data Types](https://inria.hal.science/inria-00609399), 2011, published in *Stabilization, Safety, and Security of Distributed Systems (SSS 2011)*. The paper that defines CRDTs formally.
- {: #source-kleppmann-ddia} Martin Kleppmann, [*Designing Data-Intensive Applications*](https://dataintensive.net/), O'Reilly, 2017. The standard textbook on replicated data systems, which covers CRDTs alongside the other ways of resolving conflicts between replicas.
- {: #source-microvm-book} Ishwor Gurung, [*microVMs from Scratch*](https://leanpub.com/microvm-book), fourth edition, 2026. Section 5.6.5 covers VM generation IDs and reseeding in clones of one snapshot, and section 5.6.3.2 measures a guest's clock across a snapshot and a restore.
- {: #source-popek-goldberg} Gerald J. Popek and Robert P. Goldberg, [Formal requirements for virtualizable third generation architectures](https://doi.org/10.1145/361011.361073), *Communications of the ACM* 17(7), 1974. The classic definition of a virtual machine (VM) and a virtual machine monitor (VMM).
- {: #source-amdahl-s360} Gene M. Amdahl, Gerrit A. Blaauw and Frederick P. Brooks, [Architecture of the IBM System/360](https://doi.org/10.1147/rd.82.0087), *IBM Journal of Research and Development* 8(2), 1964. Defines a machine's architecture as the interface that programs see, separate from any implementation of it, which is the idea behind the instruction set architecture (ISA).
- {: #source-orange-book} US Department of Defense, [Trusted Computer System Evaluation Criteria](https://csrc.nist.gov/files/pubs/conference/1998/10/08/proceedings-of-the-21st-nissc-1998/final/docs/early-cs-papers/dod85.pdf), DoD 5200.28-STD, 1985. Defines the trusted computing base (TCB).
- {: #source-tenex} Daniel G. Bobrow, Jerry D. Burchfiel, Daniel L. Murphy and Raymond S. Tomlinson, [TENEX, a paged time sharing system for the PDP-10](https://doi.org/10.1145/361268.361271), *Communications of the ACM* 15(3), 1972. An early operating system that shared pages copy-on-write (CoW).
- {: #source-creasy-cp67} R. J. Creasy, [The origin of the VM/370 time-sharing system](https://doi.org/10.1147/rd.255.0483), *IBM Journal of Research and Development* 25(5), 1981. The history of CP-40 and CP-67, IBM's first virtual machine systems.
- {: #source-disco} Edouard Bugnion, Scott Devine, Kinshuk Govil and Mendel Rosenblum, [Disco: running commodity operating systems on scalable multiprocessors](https://doi.org/10.1145/265924.265930), *ACM Transactions on Computer Systems* 15(4), 1997.
- {: #source-kivity-kvm} Avi Kivity, Yaniv Kamay, Dor Laor, Uri Lublin and Anthony Liguori, [kvm: the Linux virtual machine monitor](https://www.kernel.org/doc/ols/2007/ols2007v1-pages-225-230.pdf), *Proceedings of the Linux Symposium*, 2007. The paper that introduced KVM.
- {: #source-flynn-simd} Michael J. Flynn, [Very high-speed computing systems](https://doi.org/10.1109/PROC.1966.5273), *Proceedings of the IEEE* 54(12), 1966. Introduces the classification that includes single instruction, multiple data (SIMD).
- {: #source-dennard-dram} Robert H. Dennard, [Field-effect transistor memory](https://patents.google.com/patent/US3387286A), US patent 3,387,286, 1968. The one-transistor cell that dynamic RAM (DRAM) is built from.
- {: #source-landauer} Rolf Landauer, [Irreversibility and heat generation in the computing process](https://doi.org/10.1147/rd.53.0183), *IBM Journal of Research and Development* 5(3), 1961. The source of Landauer's principle.
- {: #source-sebastian-imc} Abu Sebastian, Manuel Le Gallo, Riduan Khaddam-Aljameh and Evangelos Eleftheriou, [Memory devices and applications for in-memory computing](https://doi.org/10.1038/s41565-020-0655-z), *Nature Nanotechnology* 15, 529–544, 2020. A review of analogue in-memory computing with resistive memory crossbars.
- {: #source-shastri-photonics} Bhavin J. Shastri, Alexander N. Tait, Thomas Ferreira de Lima, Wolfram H. P. Pernice, Harish Bhaskaran, C. David Wright and Paul R. Prucnal, [Photonics for artificial intelligence and neuromorphic computing](https://doi.org/10.1038/s41566-020-00754-y), *Nature Photonics* 15, 102–114, 2021. A review of photonic accelerators.
- {: #source-mead-neuromorphic} Carver Mead, [Neuromorphic electronic systems](https://doi.org/10.1109/5.58356), *Proceedings of the IEEE* 78(10), 1629–1636, 1990. The paper that introduced neuromorphic computing.
- {: #source-rice} H. G. Rice, [Classes of recursively enumerable sets and their decision problems](https://doi.org/10.1090/S0002-9947-1953-0053041-6), *Transactions of the American Mathematical Society* 74(2), 1953. The source of Rice's theorem.
- {: #source-aycock-jit} John Aycock, [A brief history of just-in-time](https://doi.org/10.1145/857076.857077), *ACM Computing Surveys* 35(2), 2003. A survey of just-in-time (JIT) compilation.
- {: #source-eros} Jonathan S. Shapiro, Jonathan M. Smith and David J. Farber, [EROS: a fast capability system](https://doi.org/10.1145/319151.319163), *Proceedings of the 17th ACM Symposium on Operating Systems Principles*, 1999.
- {: #source-horowitz} Mark Horowitz, [Computing's energy problem (and what we can do about it)](https://doi.org/10.1109/ISSCC.2014.6757323), *IEEE International Solid-State Circuits Conference (ISSCC)*, 2014. Energy per arithmetic operation and per memory access.
- {: #source-popcorn} Antonio Barbalace, Robert Lyerly, Christopher Jelesnianski, Anthony Carno, Ho-Ren Chuang, Vincent Legout and Binoy Ravindran, [Breaking the boundaries in heterogeneous-ISA datacenters](https://www.ssrg.ece.vt.edu/papers/asplos_2017.pdf), *ASPLOS*, 2017. The Popcorn Linux work.
- {: #source-hexo} Pierre Olivier, A K M Fazla Mehrab, Stefan Lankes and others, [HEXO: offloading HPC compute-intensive workloads on low-cost, low-power embedded systems](https://www.ssrg.ece.vt.edu/papers/hpdc19.pdf), *HPDC*, 2019.
- {: #source-h-container} Tong Xing, Antonio Barbalace, Pierre Olivier, Mohamed L. Karaoui and others, [H-Container: enabling heterogeneous-ISA container migration in edge computing](https://doi.org/10.1145/3524452), *ACM Transactions on Computer Systems* 39, published online 2022.
- {: #source-unifico} Nikolaos Mavrogeorgis, Christos Vasiladiotis, Pei Mu, Amir Khordadi and others, [Unifico: thread migration in heterogeneous-ISA CPUs without state transformation](https://doi.org/10.1145/3640537.3641565), *ACM SIGPLAN International Conference on Compiler Construction (CC)*, 2024.
- {: #source-mlir} Chris Lattner and others, [MLIR: a compiler infrastructure for the end of Moore's law](https://arxiv.org/abs/2002.11054), 2020. A framework for intermediate representations (IRs), including the ones that machine-learning compilers use.
- {: #source-tpu} Norman P. Jouppi and others, [In-datacenter performance analysis of a tensor processing unit](https://arxiv.org/abs/1704.04760), *ISCA*, 2017. Google's first tensor processing unit (TPU).
- {: #source-bitcoin} Satoshi Nakamoto, [Bitcoin: a peer-to-peer electronic cash system](https://bitcoin.org/bitcoin.pdf), 2008.

### Specifications and standards

- {: #source-riscv} RISC-V International, [Ratified specifications](https://riscv.org/specifications/ratified/). The RISC-V ISA.
- {: #source-intel-sdm} Intel, [Intel 64 and IA-32 Architectures Software Developer's Manual](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html). Volume 3 describes VT-x (VMX) and extended page tables (EPT).
- {: #source-pcisig} PCI-SIG, [Specifications](https://pcisig.com/specifications). PCI, PCI Express (PCIe) and Single Root I/O Virtualization (SR-IOV).
- {: #source-intel-siov} Intel, [Intel Scalable I/O Virtualization Technical Specification](https://www.intel.com/content/www/us/en/content-details/671403/intel-scalable-i-o-virtualization-technical-specification.html). Scalable IOV.
- {: #source-acpi} UEFI Forum, [Specifications](https://uefi.org/specifications). The Advanced Configuration and Power Interface (ACPI) specification.
- {: #source-intel-8254} Intel, [8254 programmable interval timer datasheet](https://www.scs.stanford.edu/10wi-cs140/pintos/specs/8254.pdf). The PC's programmable interval timer (PIT).
- {: #source-intel-tdx} Intel, [Intel Trust Domain Extensions (TDX)](https://www.intel.com/content/www/us/en/developer/tools/trust-domain-extensions/overview.html).
- {: #source-amd-sev-snp} AMD, [AMD SEV-SNP: strengthening VM isolation with integrity protection and more](https://www.amd.com/content/dam/amd/en/documents/epyc-business-docs/white-papers/SEV-SNP-strengthening-vm-isolation-with-integrity-protection-and-more.pdf), white paper, 2020.
- {: #source-arm-cca} Arm, [Arm Confidential Compute Architecture (CCA)](https://www.arm.com/architecture/security-features/arm-confidential-compute-architecture).
- {: #source-cxl} CXL Consortium, [Compute Express Link (CXL) specification](https://computeexpresslink.org/cxl-specification/).
- {: #source-rfc9293} W. Eddy (editor), [RFC 9293: Transmission Control Protocol (TCP)](https://www.rfc-editor.org/rfc/rfc9293), 2022.
- {: #source-rfc8446} E. Rescorla, [RFC 8446: The Transport Layer Security (TLS) Protocol Version 1.3](https://www.rfc-editor.org/rfc/rfc8446), 2018.
- {: #source-rfc6962} B. Laurie, A. Langley and E. Kasper, [RFC 6962: Certificate Transparency](https://www.rfc-editor.org/rfc/rfc6962), 2013.
- {: #source-ieee754} IEEE, [IEEE Standard for Floating-Point Arithmetic (IEEE 754-2019)](https://doi.org/10.1109/IEEESTD.2019.8766229), 2019. Defines NaN, the "not a number" values.
- {: #source-wasm-spec} WebAssembly Community Group, [WebAssembly Core Specification](https://webassembly.github.io/spec/core/). The WebAssembly (Wasm) standard.
- {: #source-wasm-det} WebAssembly Community Group, [Deterministic profile](https://webassembly.github.io/spec/core/appendix/profiles.html#profile-deterministic), in the WebAssembly Core Specification.

### Projects and documentation

- {: #source-firecracker} [Firecracker](https://firecracker-microvm.github.io/), the microVM monitor that AWS Lambda and Fargate run on.
- {: #source-firecracker-snapshot} Firecracker, [Snapshot support](https://github.com/firecracker-microvm/firecracker/blob/main/docs/snapshotting/snapshot-support.md), project documentation. Includes the sections on snapshot uniqueness and the VM generation ID.
- {: #source-qemu} [QEMU](https://www.qemu.org/), a generic machine emulator and virtualiser.
- {: #source-gvisor} [gVisor](https://gvisor.dev/), an application kernel that sandboxes containers.
- {: #source-cloud-hypervisor} [Cloud Hypervisor](https://www.cloudhypervisor.org/), a VMM written in Rust.
- {: #source-hyperlight} [Hyperlight](https://github.com/hyperlight-dev/hyperlight), micro-VMs that run functions with no operating system.
- {: #source-verus} [Verus](https://github.com/verus-lang/verus), a tool for verifying Rust code.
- {: #source-kvm-api} Linux kernel documentation, [The Definitive KVM API Documentation](https://docs.kernel.org/virt/kvm/api.html). Describes virtual CPUs (vCPUs).
- {: #source-pkvm} Android Open Source Project, [AVF architecture](https://source.android.com/docs/core/virtualization/architecture). Describes protected KVM (pKVM).
- {: #source-vdpa} [vDPA kernel framework](https://vdpa-dev.gitlab.io/). virtio data path acceleration (vDPA).
- {: #source-dpu} NVIDIA, [What is a DPU?](https://blogs.nvidia.com/blog/whats-a-dpu-data-processing-unit/), 2020. The data processing unit (DPU).
- {: #source-criu} [CRIU](https://github.com/checkpoint-restore/criu), Checkpoint/Restore In Userspace.
- {: #source-ebpf} Linux kernel documentation, [BPF documentation](https://docs.kernel.org/bpf/). Extended BPF (eBPF).
- {: #source-codesandbox} CodeSandbox, [How we clone a running VM in 2 seconds](https://codesandbox.io/blog/how-we-clone-a-running-vm-in-2-seconds).
- {: #source-e2b} E2B, [Sandbox snapshots](https://e2b.dev/docs/sandbox/snapshots), product documentation.
- {: #source-rr} [rr](https://rr-project.org/), a record-and-replay debugger for Linux.
- {: #source-wanco} [Wanco](https://github.com/tamaroning/wanco), a WebAssembly compiler with CPU-independent checkpoints.
- {: #source-cheri} University of Cambridge, [CHERI](https://www.cl.cam.ac.uk/research/security/ctsrd/cheri/), Capability Hardware Enhanced RISC Instructions.
- {: #source-morello} Arm, [Morello](https://www.arm.com/architecture/cpu/morello), a prototype CPU and board that implement CHERI.
- {: #source-stablehlo} OpenXLA, [StableHLO](https://openxla.org/stablehlo).
- {: #source-onnx} [ONNX](https://onnx.ai/), the Open Neural Network Exchange.
- {: #source-sel4} [seL4](https://sel4.systems/), a formally verified microkernel.
- {: #source-openzfs} [OpenZFS documentation](https://openzfs.github.io/openzfs-docs/). The ZFS file system.
- {: #source-ec2} Amazon Web Services, [Announcing Amazon Elastic Compute Cloud (Amazon EC2), beta](https://aws.amazon.com/about-aws/whats-new/2006/08/24/announcing-amazon-elastic-compute-cloud-amazon-ec2---beta/), 24 August 2006.
- {: #source-rtc} Wikipedia, [Real-time clock](https://en.wikipedia.org/wiki/Real-time_clock). The PC's real-time clock (RTC), originally the Motorola MC146818.
- {: #source-npu} Wikipedia, [Neural processing unit](https://en.wikipedia.org/wiki/Neural_processing_unit). Neural processing units (NPUs).

### Banner photograph

- {: #source-hopper-photo} Lynn Gilbert, [Grace Murray Hopper, in her office in Washington DC, 1978](https://commons.wikimedia.org/wiki/File:Grace_Murray_Hopper,_in_her_office_in_Washington_DC,_1978,_%C2%A9Lynn_Gilbert.jpg), licensed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The photograph at the top of this post and in its preview image, both of which are released under the same licence.
