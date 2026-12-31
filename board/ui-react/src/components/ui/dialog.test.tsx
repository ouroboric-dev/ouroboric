import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { Dialog, DialogContent, DialogTitle } from "./dialog";

describe("DialogContent close button", () => {
  it("gives the Radix Close a 44px target", async () => {
    render(
      <Dialog open>
        <DialogContent>
          <DialogTitle>About</DialogTitle>
        </DialogContent>
      </Dialog>,
    );
    const close = await screen.findByRole("button", { name: "Close" });
    expect(close.className).toContain("size-11");
  });

  it("omits the Radix Close when showCloseButton is false", async () => {
    render(
      <Dialog open>
        <DialogContent showCloseButton={false}>
          <DialogTitle>Drawer</DialogTitle>
        </DialogContent>
      </Dialog>,
    );
    expect(await screen.findByText("Drawer")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Close" })).not.toBeInTheDocument();
  });
});
