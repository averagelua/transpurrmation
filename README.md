## About
Transpurrmation! is a networked multiplayer game about collecting fish and helping your fellow cats. The game is written with Lua using the Love2D game library, as well as a few other tools.

![](demo.gif)

## Process

I began this project by deciding that I wanted to use Lua as my programming language. I researched different tools and frameworks for game development in Lua and came across Love2D, which seemed like a great fit the project.

After choosing the game engine, I explored additional tools and libraries that could help with development. I settled on Tiled Map Editor for designing maps, STI (Simple-Tiled-Implementation) for loading and displaying them, FlexLove for building the user interface, and sock.lua for handling multiplayer networking.

One of the biggest challenges I faced was implementing multiplayer networking. Getting everything to communicate and work properly took many hours of debugging, testing, and troubleshooting. Although it was a difficult part of the project, I eventually worked through the issues and got the networking functionality working.

Overall, this project gave me valuable experience working with Lua, exploring new libraries, and solving problems that came with building a game from the ground up.

## Tools/Libraries

- **[Lua](https://www.lua.org/)** – Main programming language.
- **[Love2D](https://love2d.org/)** – Game development framework.
- **[Tiled Map Editor](https://www.mapeditor.org/)** – Used to design and create game maps.
- **[sock.lua](https://github.com/camchenry/sock.lua)** – Multiplayer networking library.
- **[FlexLove](https://github.com/mikefreno/FlexLove)** – Used to build and manage the game's user interface.
- **[STI (Simple-Tiled-Implementation)](https://github.com/karai17/Simple-Tiled-Implementation)** – Used to load and render Tiled maps.

## Project Structure

The project is organized into three main directories which separates client, server, and shared resources.

```text
transpurrmation/
├── client/
│   ├── assets/          # Sprites and tilesets
│   ├── controllers/     # Game and character logic
│   ├── libs/            # UI libraries and dependencies
│   ├── screens/         # Game menus and screens
│   ├── ui-components/   # Reusable UI elements
│   └── main.lua         # Client entry point
│
├── server/
│   ├── maps/            # Game map data
│   ├── conf.lua         # Server configuration
│   └── main.lua         # Server entry point
│
├── shared/
│   └── libs/            # Shared networking and utility libraries
```

- **client/** – Contains everything related to the player's game experience, including graphics, gameplay logic, menus, and UI.
- **server/** – Handles multiplayer functionality, server-side game logic, and map data.
- **shared/** – Contains libraries and utilities used by both the client and server.

## Quick Start

### Prerequisites

- [Love2D](https://love2d.org/) installed on your system.
- [Git](https://git-scm.com/) installed to clone the repository.

### Installation

1. Clone the repository:

   ```bash
   git clone https://github.com/averagelua/transpurrmation.git
   ```

2. Navigate into the project directory:

   ```bash
   cd transpurrmation
   ```

### Running the Game

The game requires both the server and client to be running.

1. **Start the server** in a terminal:

   ```bash
   love server
   ```

2. **Start the client** in a separate terminal:

   ```bash
   love client
   ```

You can launch additional client instances to test multiplayer functionality. By default, the client connects to a server running locally at `localhost:22122`.
