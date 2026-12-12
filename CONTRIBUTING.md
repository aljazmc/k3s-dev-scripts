# Contributing to k3s-dev-scripts

Hello, and thank you for being here! Whether an environment doesn't start or
your favourite framework is missing, your help is welcome.

| You want to… | Do this |
| --- | --- |
| Report a bug | Look through the [issues](https://github.com/aljazmc/k3s-dev-scripts/issues) first. If it is new, open one with the command you ran, the whole output, what you expected, and your operating system and Docker version. Name the environment, such as `lamp-dev`, and add what `./project.sh kubectl get pods,events` prints. |
| Suggest an idea | Open an issue before you write the code. Tell us the problem it solves, and we will find the best way together. |
| Add an environment | Open an issue first, then see [Adding an environment](#adding-an-environment). |
| Improve the docs | Send a pull request right away. Typos count too. |

New to pull requests? You are welcome here. Open yours even if you are unsure
about something, and say what it is: we will sort it out together.

## Making a change

1. Fork the repository and create a branch from `main`, named after the change,
   such as `feat/rails-dev`.
2. Make **one change**. Two fixes are two pull requests.
3. Try it:

   ```sh
   cd lamp-dev         # the environment you changed
   ./project.sh clean
   ./project.sh start
   ./project.sh start
   docker restart k3s-dev
   ./project.sh start
   cd ..
   shellcheck */project.sh
   ```

   Start **from nothing**, as a new user does: `clean` first, then `start`. Then
   run `start` again, as it has to work on existing files too, and once more
   after a restart of the cluster. `clean` deletes your own files in the
   environment, so move them out first.

   No ShellCheck? [Install
   it](https://github.com/koalaman/shellcheck#installing), or paste the script
   into [shellcheck.net](https://www.shellcheck.net/).

4. Commit it as described in [Commits](#commits).
5. Open a pull request against `main`. Say what you changed, why, and how you
   tried it.

## Coding standards

We are easy-going about questions and strict about code. These rules hold for
every change, whoever makes it:

- **ShellCheck reports nothing.** Fix what it finds; don't silence it. If it is
  wrong, disable that one check on that one line, with a comment that says why.
- **Quote every expansion**, `"$file"`, and declare the variables of a function
  `local`.
- **Fail loudly.** Say on stderr what went wrong and what to do about it, and
  exit with 1.
- **Indent with four spaces**, never with tabs.
- **`set -euo pipefail` at the top.** A script stops at the first error, and
  never goes on as if nothing happened.
- **Pin every version**, of images, tools and packages. `latest` is not a
  version.
- **`start` can run twice.** It never overwrites a file that exists.
- **`clean` asks first.** Copy `generated()`, `confirm()` and `clean()` from
  another environment as they are. They delete people's files, so this is no
  place to be creative.
- **Files belong to the user.** Pods that write to the directory run with the
  user's own id, never as root.
- **Nothing is installed on the computer.** Docker is all we ask for, and the
  cluster is reachable from this computer only.
- **Everything goes through the ingress**, with the host name
  `<name>.localhost` for the site and one in front of it, such as
  `phpmyadmin.<name>.localhost`, for the rest. Nobody has to remember ports.
- **Everything is in the namespace of the environment**, so that `clean` leaves
  nothing behind and the others don't notice.
- **Every environment stands on its own.** It uses no file outside its
  directory. The functions under `Functions: the cluster` are the same
  everywhere: if you change one, change every copy.
- **The same software as in
  [docker-dev-scripts](https://github.com/aljazmc/docker-dev-scripts)**, so that
  people can compare the two.
- **A site is monitored without setup.** Call its directory `<name>-dev` and its
  database `database`, and `victoriametrics-lab` finds them.
- **Debian packages come from a snapshot.** Keep the `SNAPSHOT` date in the
  `Dockerfile`, so the image builds the same way next year.
- **Comments say why**, not what. The code already says what.
- **The README stays true.** A change that makes it wrong also corrects it, in
  the same pull request.

## Adding an environment

1. Copy the directory of the environment that comes closest, and name it
   `<name>-dev`.
2. Change its `project.sh` until `./project.sh start` sets up everything from
   nothing, with a working example to look at.
3. Describe it in its `README.md`, in the order of the others: what it is, the
   commands, the addresses and passwords, what `start` does, and the license of
   the software.
4. Add it to the table in the main [README](README.md#environments), raise the
   count in the badge, and add its files to `.gitignore`.

## Commits

Commit messages follow [Conventional
Commits](https://www.conventionalcommits.org/en/v1.0.0/), **without exception**.
The history is our changelog, so it has to read like one. A pull request with
other messages waits until they are rewritten.

```
<type>(<optional scope>): <what the commit does>
```

| Type | For | Example |
| --- | --- | --- |
| `feat` | a new environment or ability | `feat: add rails dev environment` |
| `fix` | something that was broken | `fix: wait for the database before the migrations` |
| `docs` | only documentation | `docs: add a troubleshooting section` |
| `refactor` | code that does the same as before | `refactor: write the manifest in one function` |
| `style` | formatting only | `style: indent the manifests with four spaces` |
| `chore` | versions, settings and housekeeping | `chore(wordpress-dev): update yarn to 4.19.0` |

1. **Pick the type by what changes for the user**, not by the size of the
   change. A new environment is a `feat`, a newer version a `chore`, unless it
   repairs something: then it is a `fix`.
2. **Write an order, in lower case, without a full stop**: `add`, not `added` or
   `adds`.
3. **Be specific.** Someone who reads only this line should know what changed.
4. **Keep it to one line** of at most 72 characters. The reasons go into the
   pull request.
5. **One commit, one change.** If you need an "and", you probably need two
   commits.
6. **Name a scope only if it helps**: the environment, as in `fix(lamp-dev): …`.
7. **Mark a breaking change** with `!`, as in `feat!:`, and explain in the pull
   request what people have to do.

| Instead of | Write | Because |
| --- | --- | --- |
| `update yarn` | `chore(wordpress-dev): update yarn to 4.19.0` | It has a type, and says which version of what. |
| `feat: Added Rails.` | `feat: add rails dev environment` | An order, in lower case, without a full stop. |
| `chore: fix routes, cleanup` | `fix(django-dev): route adminer to port 8080` | A bug fix is a `fix`. The cleanup is a commit of its own. |

Got one wrong? `git commit --amend` rewords the last commit, and
`git rebase -i main` the earlier ones.

## Before you open the pull request

- [ ] `clean`, `start` and `start` again all work in the environments I changed
- [ ] The dashboard of `victoriametrics-lab` shows them as up
- [ ] `shellcheck */project.sh` reports nothing
- [ ] Every version is pinned
- [ ] The `README.md` of the environment and the main README are still true
- [ ] No generated files are committed
- [ ] Every commit is a Conventional Commit, on one line

Thank you for taking the time. It makes a difference!
