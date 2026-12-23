# Local build environment

- Compile to Java 25. This Windows environment has JDK 27 at `C:/Users/x316739/Downloads/jdk-27.0.1.0.3`; Maven compiler plugin 3.16.0 supports it.
- Install shared dependencies with `mvn -f ../fep-npc-engine-fixtures/npc-shared/pom.xml install` before building the engine or importing it into the IDE on a fresh machine.
- Run `mvn test` for unit tests and `mvn package` for shaded artifact validation.
- The Windows Maven profile uses `../fep-npc-engine-jar/projectzomboid.jar`. Override with `-Dpz.game.jar=<absolute-path>` when needed. Keep the original game external to the shaded artifact.
- Preserve the existing hash-keyed `decompiled/` cache. It is reference source, not a compilation source root; compilation uses the original JAR.
- A standalone game JAR supports compilation but not a full game process. Server integration tests and gameplay launch tasks still require matching runtime resources and native libraries through `pz.it.home` or their launch settings. Do not start them on this JAR-only machine.
